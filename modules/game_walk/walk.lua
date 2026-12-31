local smartWalkDirs = {}
local smartWalkDir = nil
local walkEvent = nil
local lastTurn = 0
local nextWalkDir = nil
local lastWalkDir = nil
local takeoverDir = nil
local lastCancelWalkTime = 0

local TELEPORT_WALK_LOCK_MS = 50

-- A step onto a stair, ramp, hole or climbable stack is answered by the server
-- with the landing on the other floor. Any walk sent before that landing arrives
-- was aimed from the old floor, but the server (Game::playerMove) runs it from
-- wherever the player stands, so it became an unpredicted step on the new floor:
-- a held key's next step leaving before the landing came back read as a double
-- step, a shove forward. Nothing more is sent until the landing or a cancel; the
-- cap only keeps a floor change the server never makes from locking the keys.
local FLOOR_CHANGE_WAIT_MS = 1000
local floorChangeSentAt = nil
-- Releasing a turn key a moment before its modifier must not step.
local TURN_RELEASE_WALK_LOCK_MS = 50

local NOCLIP_OPCODE = 66
local noclip = false

local BLOCKED_STEPS_OPCODE = 77
-- Eight '0'/'1' characters, one per direction in Otc::Direction order, saying
-- which of the steps around us the server would refuse right now. It arrives on
-- every step we take and again whenever it changes; nil until the first lands.
local blockedSteps = nil

-- Azerus's Blinding Book reverses the player's walking for a few seconds. The
-- server flips every keyboard step (Game::playerMove), so the key pressed is
-- still what is sent and only the prediction is flipped here; flipping both
-- would cancel out. Payload: the milliseconds left, "0" ends it.
local REVERSED_WALK_OPCODE = 104
local reversedUntil = 0
local REVERSED_DIRS = {
    [North] = South, [South] = North, [East] = West, [West] = East,
    [NorthEast] = SouthWest, [SouthWest] = NorthEast,
    [NorthWest] = SouthEast, [SouthEast] = NorthWest
}


local keys = {
    { "Up",      North },
    { "Right",   East },
    { "Down",    South },
    { "Left",    West },
    { "Numpad8", North },
    { "Numpad9", NorthEast },
    { "Numpad6", East },
    { "Numpad3", SouthEast },
    { "Numpad2", South },
    { "Numpad1", SouthWest },
    { "Numpad4", West },
    { "Numpad7", NorthWest },
}

local turnKeys = {
    { "Control+Up",    North },
    { "Control+Right", East },
    { "Control+Down",  South },
    { "Control+Left",  West },
}

local function getWasdTurnModifier()
    if modules and modules.client_options and modules.client_options.getOption and modules.client_options.getOption('turnCharacterWithShiftWASD') then
        return "Shift"
    end

    return "Control"
end

local function getWasdTurnKey(key)
    return string.format("%s+%s", getWasdTurnModifier(), key)
end

local wasdTurnBindings = {}

local function isWasdTurnModifierPressed()
    local keyboardModifiers = g_keyboard.getModifiers()
    if getWasdTurnModifier() == "Shift" then
        return bit.band(keyboardModifiers, KeyboardShiftModifier) ~= 0
    end

    return bit.band(keyboardModifiers, KeyboardCtrlModifier) ~= 0
end

WalkController = Controller:new()

--- Stops the smart walking process.
local function stopSmartWalk()
    smartWalkDirs = {}
    smartWalkDir = nil
end

--- Cancels the current walk event if active.
local function cancelWalkEvent()
    if walkEvent then
        removeEvent(walkEvent)
        walkEvent = nil
    end
    nextWalkDir = nil
end

--- Generalized floor change check.
local function canChangeFloor(pos, deltaZ)
    if deltaZ == 0 then
        return false
    end
    local player = g_game.getLocalPlayer()
    if not player then
        return false
    end

    local toPos = {x = pos.x, y = pos.y, z = pos.z + deltaZ}
    local toTile = g_map.getTile(toPos)
    if not toTile then
        return false
    end

    if deltaZ > 0 then
        -- Going DOWN. A climb either way makes the server drop every blocking
        -- item and creature from the check (Game::getStepDestination), so only a
        -- ground is asked for: isWalkable() would apply the stack-height rule with
        -- no tile to step from, call the parcels a wall, and leave the player on
        -- the roof.
        if toTile:hasElevation(3) then
            return toTile:getGround() ~= nil
        end
        return toTile:isWalkable() and toTile:hasFloorChange()
    end
    -- deltaZ < 0
    -- Going UP from a stack of 3 onto the floor above.
    local fromTile = g_map.getTile(player:getPosition())
    return fromTile and fromTile:hasElevation(3) and toTile:getGround() ~= nil
end

--- Whether the server has told us it would refuse this step.
local function isStepBlocked(dir)
    return blockedSteps ~= nil and blockedSteps:sub(dir + 1, dir + 1) == '1'
end

local blockedStepSentAt = {}

--- A refused step may be re-sent no more often than an accepted one would be.
--- Nothing else throttles it: the throttle on a normal walk is the prewalk, whose
--- Creature::walk restarts m_walkTimer and so makes canWalk() false for a whole
--- step. With the prediction suppressed that timer never restarts, and the 1 ms
--- key repeat bindWalkKey sets would send a walk packet per tick until the
--- server's cancel came back -- past maxPacketsPerSecond, which drops the
--- connection. Capping it at the rate walking already runs at cannot flood by
--- construction, and still probes often enough that a mask gone stale costs a
--- fraction of a second rather than the step.
local function mayRetryBlockedStep(dir, player)
    local now = g_clock.millis()
    local sentAt = blockedStepSentAt[dir]
    if sentAt and now - sentAt < math.max(player:getStepDuration(), 100) then
        return false
    end

    blockedStepSentAt[dir] = now
    return true
end

--- Makes the player walk in the given direction.
local function walk(dir)
    local player = g_game.getLocalPlayer()
    if not player or g_game.isDead() or player:isDead() then
        return
    end

    if player:isWalkLocked() then
        nextWalkDir = nil
        return
    end

    -- A walk key was pressed, whether the step can be made or not: walking away stops
    -- fishing (game_fishing, game_bigfish).
    signalcall(g_game.onWalkKey, dir)

    local sentDir = dir
    if g_clock.millis() < reversedUntil then
        dir = REVERSED_DIRS[dir] or dir
    end

    if g_game.isFollowing() then
        g_game.cancelFollow()
    end

    -- Before the stop branch below: a chase in progress is a server walk, and that
    -- branch returns without walking, so g_game.walk's onWalk never fires for it.
    g_game.dropChaseForManualWalk()

    -- A key pressed during a click-walk is sent as a walk, not a stop: the
    -- server swaps its path for this one step (Game::playerMove), so the key
    -- takes over on the very next step. A stop finished that step, cancelled,
    -- and locked the keys for one more before the key did anything. Sent once
    -- per server step; the held key's repeats wait for onWalkFinish.
    local isAutoWalking = player:isAutoWalking()
    if isAutoWalking or player:isServerWalking() then
        if isAutoWalking then
            player:stopAutoWalk()
        end
        if takeoverDir ~= dir then
            takeoverDir = dir
            modules.game_interface.lastManualWalk = g_clock.millis()
            g_game.walk(sentDir)
        end
        return
    end
    takeoverDir = nil

    if floorChangeSentAt and g_clock.millis() - floorChangeSentAt < FLOOR_CHANGE_WAIT_MS then
        return
    end
    floorChangeSentAt = nil

    if not player:canWalk() then
        if lastWalkDir ~= dir then
            -- the key, not the step: walk() flips it again when it is replayed
            nextWalkDir = sentDir
        end
        return
    end

    nextWalkDir = nil
    lastWalkDir = dir

    local changesFloor = false
    if g_game.getFeature(GameAllowPreWalk) then
        local toPos = Position.translatedToDirection(player:getPosition(), dir)
        local toTile = g_map.getTile(toPos)
        changesFloor = toTile ~= nil and toTile:hasFloorChange()
        if toTile and toTile:isWalkableFrom(g_map.getTile(player:getPosition())) then
            -- The tile looks walkable from here, but the server has already said
            -- it would refuse the step: a blocking= override in items.xml, a
            -- reserved map action id, an ITEM_ATTRIBUTE_BLOCKSOLID set by a
            -- script, or a pz-lock zone edge -- none of which the 8.6 tile packet
            -- can carry. Predicting it draws the step and snaps back a round trip
            -- later, which is the shove. The walk is still sent, deliberately: a
            -- mask that has gone stale then costs one unpredicted step rather
            -- than a step the client refuses on its own and the server allows.
            if not isStepBlocked(dir) then
                player:preWalk(dir)
            elseif not mayRetryBlockedStep(dir, player) then
                return false
            end
        elseif noclip then
            -- The server accepts these steps, so predict them like any other
            -- walk; without a prewalk each one waits a full round-trip. Only
            -- when the tile is known: an unknown one the server rejects too,
            -- and predicting it would lurch and snap back.
            if toTile then
                player:preWalk(dir)
            end
        elseif dir < Directions.NorthEast and (canChangeFloor(toPos, 1) or canChangeFloor(toPos, -1)) then
            -- Only a straight step climbs a roof or a stack of three, or steps off
            -- one (Game::getStepDestination); the server refuses a diagonal one.
            changesFloor = true
        else
            return false
        end
    end

    if changesFloor then
        floorChangeSentAt = g_clock.millis()
    end
    modules.game_interface.lastManualWalk = g_clock.millis()
    g_game.walk(sentDir)
    return true
end

local function removeWalkDir(dir)
    for i = #smartWalkDirs, 1, -1 do
        if smartWalkDirs[i].dir == dir then
            table.remove(smartWalkDirs, i)
        end
    end
end

--- Recomputes smartWalkDir from the keys still physically held. A key whose
--- key-up never reached us (released while the walk keys were unbound for chat,
--- or while a text field had focus, or put there by a turn) would otherwise sit
--- in the list for good and steer the next queued step its way.
local function refreshWalkDir()
    for i = #smartWalkDirs, 1, -1 do
        local key = smartWalkDirs[i].key
        if not key or not g_keyboard.isKeyPressed(key) then
            table.remove(smartWalkDirs, i)
        end
    end

    if #smartWalkDirs == 0 then
        stopSmartWalk()
        return
    end

    smartWalkDir = smartWalkDirs[1].dir

    if modules.client_options.getOption('smartWalk') and #smartWalkDirs > 1 then
        local diagonalMap = {
            [North] = { [West] = NorthWest, [East] = NorthEast },
            [South] = { [West] = SouthWest, [East] = SouthEast },
            [West]  = { [North] = NorthWest, [South] = SouthWest },
            [East]  = { [North] = NorthEast, [South] = SouthEast }
        }

        for _, entry in ipairs(smartWalkDirs) do
            if diagonalMap[smartWalkDir] and diagonalMap[smartWalkDir][entry.dir] then
                smartWalkDir = diagonalMap[smartWalkDir][entry.dir]
                break
            end
        end
    end
end

--- Changes the current walking direction.
local function changeWalkDir(dir, pop, key)
    removeWalkDir(dir)
    if not pop then
        table.insert(smartWalkDirs, 1, { dir = dir, key = key })
    end
    refreshWalkDir()
end

--- Adds a walk event with an optional delay.
local function addWalkEvent(dir, delay)
    if g_clock.millis() - lastCancelWalkTime > 20 then
        cancelWalkEvent()
        lastCancelWalkTime = g_clock.millis()
    end

    local action = function()
        if g_keyboard.getModifiers() == KeyboardNoModifier then
            refreshWalkDir()
            walk(smartWalkDir or dir)
        end
    end

    walkEvent = delay ~= nil and delay > 0 and scheduleEvent(action, delay) or addEvent(action)
end

--- Initiates a smart walk in the given direction.
function smartWalk(dir)
    addWalkEvent(dir)
end

--- Handles turning the player.
local function turn(dir, repeated)
    local player = g_game.getLocalPlayer()
    if player:isWalking() and player:getDirection() == dir then
        return
    end

    cancelWalkEvent()

    local TURN_DELAY_REPEATED = 150
    local TURN_DELAY_DEFAULT = 50

    local delay = repeated and TURN_DELAY_REPEATED or TURN_DELAY_DEFAULT

    if lastTurn + delay < g_clock.millis() then
        g_game.turn(dir)
        changeWalkDir(dir)
        lastTurn = g_clock.millis()
    end
end

--- Binds movement keys to their respective directions.
local function bindKeys()
    modules.game_interface.getRootPanel():setAutoRepeatDelay(200)

    for _, keyDir in ipairs(keys) do bindWalkKey(keyDir[1], keyDir[2]) end
    for _, keyDir in ipairs(turnKeys) do bindTurnKey(keyDir[1], keyDir[2]) end
end

local function unbindKeys()
    for _, keyDir in ipairs(keys) do unbindWalkKey(keyDir[1]) end
    for _, keyDir in ipairs(turnKeys) do unbindTurnKey(keyDir[1]) end
end

--- Handles player teleportation events.
local function onTeleport(player, newPos, oldPos)
    floorChangeSentAt = nil
    if not newPos or not oldPos then
        return
    end

    local offsetX = math.abs(Position.offsetX(newPos, oldPos))
    local offsetY = math.abs(Position.offsetY(newPos, oldPos))
    local offsetZ = math.abs(Position.offsetZ(newPos, oldPos))

    -- A stair or ladder step gets no lock: the server's stairJumpExhaustion only
    -- pacifies, so any walk lock here would be dead time.
    if offsetX >= 3 or offsetY >= 3 or offsetZ >= 2 then
        player:lockWalk(TELEPORT_WALK_LOCK_MS)
    end
end

--- Handles the end of a walking event.
local function onWalkFinish(player)
    takeoverDir = nil
    if nextWalkDir then
        if not g_game.getFeature(GameAllowPreWalk) then
            walk(nextWalkDir)
        else
            addWalkEvent(nextWalkDir, 50)
        end
    end
end

local function onAutoWalk(player)
end

--- Handles cancellation of a walking event.
local function onCancelWalk(player)
    floorChangeSentAt = nil
    player:lockWalk(50)
end

--- Initializes the WalkController.
function WalkController:onInit()
    bindKeys()
end

function WalkController:onTerminate()
    unbindKeys()
end

--- Sets up game-related events for the WalkController.
function WalkController:onGameStart()
    noclip = false
    floorChangeSentAt = nil
    ProtocolGame.registerExtendedOpcode(NOCLIP_OPCODE, function(protocol, opcode, buffer)
        noclip = buffer == '1'
    end)

    blockedSteps = nil
    blockedStepSentAt = {}
    ProtocolGame.registerExtendedOpcode(BLOCKED_STEPS_OPCODE, function(protocol, opcode, buffer)
        blockedSteps = #buffer == 8 and buffer or nil
    end)

    reversedUntil = 0
    ProtocolGame.registerExtendedOpcode(REVERSED_WALK_OPCODE, function(protocol, opcode, buffer)
        reversedUntil = g_clock.millis() + (tonumber(buffer) or 0)
    end)

    self:registerEvents(g_game, {
        onGameStart = onGameStart,
        onTeleport = onTeleport,
        onAutoWalk = onAutoWalk
    })

    self:registerEvents(LocalPlayer, {
        onCancelWalk = onCancelWalk,
        onWalkFinish = onWalkFinish,
        onAutoWalk = onAutoWalk
    })

    -- registerEvents rather than assignment: game_interface hangs its own
    -- offline focus guard on this same field, and an assignment replaced it.
    self:registerEvents(modules.game_interface.getRootPanel(), {
        onFocusChange = stopSmartWalk
    })
    modules.game_joystick.addOnJoystickMoveListener(function(dir) g_game.walk(dir) end)

    if not g_game.isOfficialTibia() then
        g_game.enableFeature(GameForceFirstAutoWalkStep)
    else
        g_game.disableFeature(GameForceFirstAutoWalkStep)
    end
end

--- Cleans up resources when the game ends.
function WalkController:onGameEnd()
    ProtocolGame.unregisterExtendedOpcode(NOCLIP_OPCODE)
    noclip = false
    ProtocolGame.unregisterExtendedOpcode(BLOCKED_STEPS_OPCODE)
    blockedSteps = nil
    blockedStepSentAt = {}
    ProtocolGame.unregisterExtendedOpcode(REVERSED_WALK_OPCODE)
    reversedUntil = 0
    stopSmartWalk()
end

--- A walk key the player has bound as a hotkey is the hotkey's, not a step.
local function isTakenByHotkey(key)
    return modules.game_hotkeys ~= nil and modules.game_hotkeys.isAssignedHotkey(key)
end

--- Utility functions for binding and unbinding keys.
function bindWalkKey(key, dir)
    local gameRootPanel = modules.game_interface.getRootPanel()

    g_keyboard.bindKeyDown(key, function()
        if isTakenByHotkey(key) then
            return
        end
        g_keyboard.setKeyDelay(key, 1)
        changeWalkDir(dir, false, key)
    end, gameRootPanel, true)

    g_keyboard.bindKeyUp(key, function()
        g_keyboard.setKeyDelay(key, 30)
        changeWalkDir(dir, true)
    end, gameRootPanel, true)

    g_keyboard.bindKeyPress(key, function()
        if isTakenByHotkey(key) then
            return
        end
        smartWalk(dir)
    end, gameRootPanel)
end

function bindTurnKey(key, dir)
    local gameRootPanel = modules.game_interface.getRootPanel()

    g_keyboard.bindKeyDown(key, function() turn(dir, false) end, gameRootPanel)
    g_keyboard.bindKeyPress(key, function() turn(dir, true) end, gameRootPanel)
    g_keyboard.bindKeyUp(key, function()
        local player = g_game.getLocalPlayer()
        if player then player:lockWalk(TURN_RELEASE_WALK_LOCK_MS) end
    end, gameRootPanel)
end

function bindWasdTurnKeys()
    local gameRootPanel = modules.game_interface.getRootPanel()
    local keyToDirection = {
        W = North,
        D = East,
        S = South,
        A = West
    }

    for key, dir in pairs(keyToDirection) do
        local keyDownCallback = function()
            if isWasdTurnModifierPressed() then
                turn(dir, false)
            end
        end
        local keyPressCallback = function()
            if isWasdTurnModifierPressed() then
                turn(dir, true)
            end
        end
        local keyUpCallback = function()
            if isWasdTurnModifierPressed() then
                local player = g_game.getLocalPlayer()
                if player then
                    player:lockWalk(TURN_RELEASE_WALK_LOCK_MS)
                end
            end
        end

        wasdTurnBindings[key] = {
            down = keyDownCallback,
            press = keyPressCallback,
            up = keyUpCallback
        }

        g_keyboard.bindKeyDown(key, keyDownCallback, gameRootPanel)
        g_keyboard.bindKeyPress(key, keyPressCallback, gameRootPanel)
        g_keyboard.bindKeyUp(key, keyUpCallback, gameRootPanel)
    end

    bindTurnKey(getWasdTurnKey("W"), North)
    bindTurnKey(getWasdTurnKey("D"), East)
    bindTurnKey(getWasdTurnKey("S"), South)
    bindTurnKey(getWasdTurnKey("A"), West)
end

function unbindWalkKey(key)
    local gameRootPanel = modules.game_interface.getRootPanel()
    g_keyboard.unbindKeyDown(key, gameRootPanel)
    g_keyboard.unbindKeyUp(key, gameRootPanel)
    g_keyboard.unbindKeyPress(key, gameRootPanel)
end

function unbindWasdTurnKeys()
    local gameRootPanel = modules.game_interface.getRootPanel()
    for key, callbacks in pairs(wasdTurnBindings) do
        g_keyboard.unbindKeyDown(key, callbacks.down, gameRootPanel)
        g_keyboard.unbindKeyPress(key, callbacks.press, gameRootPanel)
        g_keyboard.unbindKeyUp(key, callbacks.up, gameRootPanel)
        wasdTurnBindings[key] = nil
    end

    for _, modifier in ipairs({ "Control", "Shift" }) do
        unbindTurnKey(modifier .. "+W")
        unbindTurnKey(modifier .. "+D")
        unbindTurnKey(modifier .. "+S")
        unbindTurnKey(modifier .. "+A")
    end
end

function unbindTurnKey(key)
    local gameRootPanel = modules.game_interface.getRootPanel()
    g_keyboard.unbindKeyDown(key, gameRootPanel)
    g_keyboard.unbindKeyPress(key, gameRootPanel)
    g_keyboard.unbindKeyUp(key, gameRootPanel)
end
