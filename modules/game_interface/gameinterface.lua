gameRootPanel = nil
gameMapPanel = nil
gameMainRightPanel = nil
gameRightPanel = nil
gameRightExtraPanel = nil
gameLeftPanel = nil
gameLeftExtraPanel = nil
gameSelectedPanel = nil
panelsList = {}
panelsRadioGroup = nil
gameTopPanel = nil
gameBottomStatsBarPanel = nil
gameBottomPanel = nil
showTopMenuButton = nil
logoutButton = nil
logOutMainButton = nil
mouseGrabberWidget = nil
countWindow = nil
logoutWindow = nil
exitWindow = nil
bottomSplitter = nil
-- timestamp of the last manual keyboard walk, refreshed by game_walk and read
-- by consumers to pause automation while the player walks;
-- defined here so it is always present whenever this module is loaded
lastManualWalk = 0
limitedZoom = false
currentViewMode = 0
-- 29x15, not 27x14: MapView::calcFramebufferSource crops a column off each side
-- and the top row, which leaves exactly the 13/13/6/7 creature box on screen.
-- Width and height must stay odd (MapView::setVisibleDimension rejects even).
VIEW_DIMENSION = { width = 29, height = 15 }
VIEW_MODE_SETTING = 'gameViewMode'
-- View modes 0 and 1 are the old between-the-panels views; nothing picks them any more, but
-- show() still passes through 0 at every login.
-- 2: the map fills the screen and everything is drawn over it (Oak and Classic).
VIEW_FULLSCREEN = 2
-- 3: "Classic + Gamewindow" (Mike, 30 Dec 2026): the map in its own window between the side
-- panels, the chat under it and nothing over it, like the old client. It shows exactly the
-- squares the full screen shows on the same monitor (fitGamewindow), so neither look sees more.
VIEW_GAMEWINDOW = 3
-- The least room the chat keeps under the map there, the action bars not counted.
local GAMEWINDOW_CHAT_HEIGHT = 170
local gameWindowFrame = nil
local gamewindowActive = false
-- The splitter's own margin while the gamewindow moves it, so that is what gets saved.
local splitterMarginOutside = nil
leftIncreaseSidePanels = nil
leftDecreaseSidePanels = nil
rightIncreaseSidePanels = nil
rightDecreaseSidePanels = nil

gameBottomActionPanel = nil
gameLeftActionPanel = nil
gameRightActionPanel = nil
gameBottomLockPanel = nil
gameRightLockPanel = nil
gameLeftLockPanel = nil

hookedMenuOptions = {}
focusReason = {}
local lastStopAction = 0
local mobileConfig = {
    mobileWidthJoystick = 0,
    mobileWidthShortcuts = 0,
    mobileHeightJoystick = 0,
    mobileHeightShortcuts = 0
}
local isExtendedViewActive = false
local actionBarPanelTint = '#ffffff88'

function getMinimumChatHeight()
    local density = 1
    if g_window.getDisplayDensity then
        density = g_window.getDisplayDensity() or 1
    end

    return math.max(90, math.floor((102 * math.max(density, 1)) + 0.5))
end

-- Right-clicking an NPC says "hi"; right-clicking the same NPC again while it
-- is still talking to you says the word that opens its shop ("trade", or
-- "spells" for the spell sellers). NPCs without a shop just get "hi" again.
-- The server's npchandler reports each conversation on NPC_FOCUS_OPCODE:
-- "focus|<npcId>|<word>" when it starts (word empty: no shop) and
-- "release|<npcId>" when it ends.
local NPC_FOCUS_OPCODE = 205
local npcConversations = {} -- [npcId] = trade word ('' when the NPC has no shop)

local function onNpcFocus(protocol, opcode, buffer)
    local action, id, word = buffer:match('^(%a+)|(%d+)|?(.*)$')
    id = tonumber(id)
    if not id then
        return
    end
    if action == 'focus' then
        npcConversations[id] = word
    elseif action == 'release' then
        npcConversations[id] = nil
    end
end

-- Ground tiles the server has a use script for ("x:y:z;..." at login), exempt
-- from the bare-ground filter in processMouseAction so a right-click uses them.
local USABLE_GROUNDS_OPCODE = 85
local usableGrounds = {}

local function groundKey(pos)
    return pos.x .. ':' .. pos.y .. ':' .. pos.z
end

-- The server answers a use, open or pickup of a map item out of reach by walking
-- the player to it, so with right-click walking disabled such a click must not
-- be sent at all. LuaForceUseItemIds (gamelib/thing.lua) are the exception: their
-- server action allows far use, so the server uses them from where the player
-- stands (the whirlpool marker: Game::playerUseItem, isFarUseAllowed).
local function rightClickWouldWalk(thing)
    if not thing or not modules.client_options.getOption('disableRightClickWalk') then
        return false
    end
    if thing:isItem() and LuaForceUseItemIds[thing:getId()] then
        return false
    end
    local pos = thing:getPosition()
    local player = g_game.getLocalPlayer()
    if not pos or pos.x == 0xffff or not player then
        return false
    end
    local playerPos = player:getPosition()
    return pos.z ~= playerPos.z or math.abs(pos.x - playerPos.x) > 1 or math.abs(pos.y - playerPos.y) > 1
end

local function onUsableGrounds(protocol, opcode, buffer)
    usableGrounds = {}
    for key in buffer:gmatch('[^;]+') do
        usableGrounds[key] = true
    end
end

-- Tiles holding the player's own land plots ("x:y:z;..." at login and after
-- every place or pack), which get "Pack" in the right-click menu. Must match
-- FarmingConfig.plotsOpcode in the server's data/farming/farming_config.lua.
local PLOTS_OPCODE = 90
local plotTiles = {}

local function onPlotTiles(protocol, opcode, buffer)
    plotTiles = {}
    for key in buffer:gmatch('[^;]+') do
        plotTiles[key] = true
    end
end

-- Tiles holding the player's own laid house rugs, in the same shape. Must match
-- HouseRugs.opcode in the server's data/scripts/house_rugs/house_rugs.lua.
local RUGS_OPCODE = 106
local rugTiles = {}

local function onRugTiles(protocol, opcode, buffer)
    rugTiles = {}
    for key in buffer:gmatch('[^;]+') do
        rugTiles[key] = true
    end
end

local function talkToNpc(npc)
    local word = npcConversations[npc:getId()]
    g_game.talk(word and word ~= '' and word or 'hi')
end

local function applyActionBarTransparency()
    gameLeftActionPanel:setImageColor(actionBarPanelTint)
    gameRightActionPanel:setImageColor(actionBarPanelTint)
    gameBottomActionPanel:setImageColor(actionBarPanelTint)

    local lockLeftPanel = gameRootPanel and gameRootPanel:recursiveGetChildById('lockLeftPanel')
    local lockRightPanel = gameRootPanel and gameRootPanel:recursiveGetChildById('lockRightPanel')
    local lockPanel = gameRootPanel and gameRootPanel:recursiveGetChildById('lockPanel')
    if lockLeftPanel then
        lockLeftPanel:setImageColor(actionBarPanelTint)
    end
    if lockRightPanel then
        lockRightPanel:setImageColor(actionBarPanelTint)
    end
    if lockPanel then
        lockPanel:setImageColor(actionBarPanelTint)
    end
end

local function updateSidePanelButtons()
    local clientOptions = modules.client_options
    if not clientOptions or not clientOptions.getOption then
        leftIncreaseSidePanels:setEnabled(true)
        leftDecreaseSidePanels:setEnabled(not g_platform.isMobile())
        rightIncreaseSidePanels:setEnabled(true)
        rightDecreaseSidePanels:setEnabled(false)
        return
    end

    leftIncreaseSidePanels:setEnabled(not clientOptions.getOption('showLeftExtraPanel'))
    if g_platform.isMobile() then
        leftDecreaseSidePanels:setEnabled(false)
    else
        leftDecreaseSidePanels:setEnabled(
            clientOptions.getOption('showLeftPanel') or
            clientOptions.getOption('showLeftExtraPanel'))
    end
    rightIncreaseSidePanels:setEnabled(not clientOptions.getOption('showRightExtraPanel'))
    rightDecreaseSidePanels:setEnabled(clientOptions.getOption('showRightExtraPanel'))
end

local function applyMobileMargins()
    if g_platform.isMobile() then
        gameRightPanel:setMarginBottom(mobileConfig.mobileHeightShortcuts)
        gameLeftPanel:setMarginBottom(mobileConfig.mobileHeightJoystick)
    end
end

function init()
    g_ui.importStyle('styles/countwindow')
    g_ui.importStyle('styles/countStashWindow')

    connect(g_game, {
        onGameStart = onGameStart,
        onGameEnd = onGameEnd,
        onLoginAdvice = onLoginAdvice
    }, true)
    ProtocolGame.registerExtendedOpcode(NPC_FOCUS_OPCODE, onNpcFocus)
    ProtocolGame.registerExtendedOpcode(USABLE_GROUNDS_OPCODE, onUsableGrounds)
    ProtocolGame.registerExtendedOpcode(PLOTS_OPCODE, onPlotTiles)
    ProtocolGame.registerExtendedOpcode(RUGS_OPCODE, onRugTiles)

    -- Call load AFTER game window has been created and
    -- resized to a stable state, otherwise the saved
    -- settings can get overridden by false onGeometryChange
    -- events
    if g_app.hasUpdater() then
        connect(g_app, {
            onUpdateFinished = load,
        })
    else
        connect(g_app, {
            onRun = load,
        })
    end

    connect(g_app, {
        onExit = save
    })

    gameRootPanel = g_ui.displayUI('gameinterface')
    gameRootPanel:hide()
    gameRootPanel:lower()
    gameRootPanel.onGeometryChange = updateStretchShrink
    connect(gameRootPanel, { onFocusChange = onRootPanelFocusChange })
    connect(rootWidget, { onChildFocusChange = onRootChildFocusChange })

    mouseGrabberWidget = gameRootPanel:getChildById('mouseGrabber')
    mouseGrabberWidget.onMouseRelease = onMouseGrabberRelease

    bottomSplitter = gameRootPanel:getChildById('bottomSplitter')
    gameMapPanel = gameRootPanel:getChildById('gameMapPanel')
    gameWindowFrame = gameRootPanel:getChildById('gameWindowFrame')
    connect(gameWindowFrame, { onGeometryChange = fitGamewindow })
    gameRightPanel = gameRootPanel:getChildById('gameRightPanel')
    gameMainRightPanel = gameRootPanel:getChildById('gameMainRightPanel') or gameRightPanel
    gameRightExtraPanel = gameRootPanel:getChildById('gameRightExtraPanel')
    gameLeftExtraPanel = gameRootPanel:getChildById('gameLeftExtraPanel')
    gameLeftPanel = gameRootPanel:getChildById('gameLeftPanel')
    gameBottomPanel = gameRootPanel:getChildById('gameBottomPanel')
    gameTopPanel = gameRootPanel:getChildById('gameTopPanel')
    connect(gameTopPanel, { onGeometryChange = fitGamewindow }) -- the stats bar above the map
    gameBottomStatsBarPanel = gameRootPanel:getChildById('gameBottomStatsBarPanel')
    gameBottomPanel:getChildById('bottomResizeBorder'):setMinimum(getMinimumChatHeight())

    leftIncreaseSidePanels = gameRootPanel:getChildById('leftIncreaseSidePanels')
    leftDecreaseSidePanels = gameRootPanel:getChildById('leftDecreaseSidePanels')
    rightIncreaseSidePanels = gameRootPanel:getChildById('rightIncreaseSidePanels')
    rightDecreaseSidePanels = gameRootPanel:getChildById('rightDecreaseSidePanels')

    gameBottomActionPanel = gameRootPanel:getChildById('gameBottomActionPanel')
    gameRightActionPanel = gameRootPanel:getChildById('gameRightActionPanel')
    gameLeftActionPanel = gameRootPanel:getChildById('gameLeftActionPanel')
    gameBottomLockPanel = gameRootPanel:recursiveGetChildById('bottomLock')
    gameRightLockPanel = gameRootPanel:recursiveGetChildById('rightLock')
    gameLeftLockPanel = gameRootPanel:recursiveGetChildById('leftLock')

    applyActionBarTransparency()

    updateSidePanelButtons()
    applyMobileMargins()

    panelsList = { {
        panel = gameRightPanel,
        checkbox = gameRootPanel:getChildById('gameSelectRightColumn')
    }, {
        panel = gameRightExtraPanel,
        checkbox = gameRootPanel:getChildById('gameSelectRightExtraColumn')
    }, {
        panel = gameLeftPanel,
        checkbox = gameRootPanel:getChildById('gameSelectLeftColumn')
    }, {
        panel = gameLeftExtraPanel,
        checkbox = gameRootPanel:getChildById('gameSelectLeftExtraColumn')
    } }

    panelsRadioGroup = UIRadioGroup.create()
    for k, v in pairs(panelsList) do
        panelsRadioGroup:addWidget(v.checkbox)
        connect(v.checkbox, {
            onCheckChange = onSelectPanel
        })
    end
    panelsRadioGroup:selectWidget(panelsList[1].checkbox)

    logoutButton = modules.client_topmenu.addTopRightToggleButton('logoutButton', tr('Exit'), '/images/topbuttons/logout',
        tryLogout, true)

    gameMapPanel.onClick = toggleInternalFocus
    gameRightPanel.onClick = toggleInternalFocus
    gameRightExtraPanel.onClick = toggleInternalFocus
    gameLeftExtraPanel.onClick = toggleInternalFocus
    gameLeftPanel.onClick = toggleInternalFocus
    gameBottomPanel.onClick = toggleInternalFocus

    showTopMenuButton = gameMapPanel:getChildById('showTopMenuButton')
    showTopMenuButton.onClick = function()
        modules.client_topmenu.toggle()
    end

    bindKeys()

    if g_game.isOnline() then
        show()
    end

    StatsBar.init()
end

function bindKeys()
    gameRootPanel:setAutoRepeatDelay(50)

    g_keyboard.bindKeyPress('Ctrl+=', function()
        gameMapPanel:zoomIn()
    end, gameRootPanel)
    g_keyboard.bindKeyPress('Ctrl+-', function()
        gameMapPanel:zoomOut()
    end, gameRootPanel)

    Keybind.new("Movement", "Stop All Actions", "Escape", "", true)
    Keybind.bind("Movement", "Stop All Actions", {
        {
            type = KEY_PRESS,
            callback = function()
                if modules.game_hotkeys
                    and modules.game_hotkeys.isUiHotkeyFocusBlocked
                    and modules.game_hotkeys.isUiHotkeyFocusBlocked() then
                    return
                end

                if lastStopAction + 50 > g_clock.millis() then
                    return
                end

                lastStopAction = g_clock.millis()
                g_game.cancelAttackAndFollow()
            end,
        }
    }, gameRootPanel)

    Keybind.new("Misc", "Logout", "Ctrl+L", "Ctrl+Q")
    Keybind.bind("Misc", "Logout", {
        {
            type = KEY_PRESS,
            callback = function() tryLogout(false) end,
        }
    }, gameRootPanel)

    Keybind.new("UI", "Clear All Texts", "Ctrl+W", "")
    Keybind.bind("UI", "Clear All Texts", {
        {
            type = KEY_DOWN,
            callback = function()
                g_map.cleanTexts()
                modules.game_textmessage.clearMessages()
            end,
        }
    }, gameRootPanel)

    g_keyboard.bindKeyDown('Ctrl+.', nextViewMode, gameRootPanel)
end

function terminate()
    StatsBar.terminate()

    hide()
    if g_app.hasUpdater() then
        disconnect(g_app, {
            onUpdateFinished = load,
        })
    else
        disconnect(g_app, {
            onRun = load,
        })
    end
    disconnect(g_app, {
        onExit = save,
    })

    hookedMenuOptions = {}

    disconnect(rootWidget, { onChildFocusChange = onRootChildFocusChange })
    disconnect(g_game, {
        onGameStart = onGameStart,
        onGameEnd = onGameEnd,
        onLoginAdvice = onLoginAdvice
    })
    ProtocolGame.unregisterExtendedOpcode(NPC_FOCUS_OPCODE, onNpcFocus)
    ProtocolGame.unregisterExtendedOpcode(USABLE_GROUNDS_OPCODE, onUsableGrounds)
    ProtocolGame.unregisterExtendedOpcode(PLOTS_OPCODE, onPlotTiles)
    ProtocolGame.unregisterExtendedOpcode(RUGS_OPCODE, onRugTiles)

    for k, v in pairs(panelsList) do
        disconnect(v.checkbox, {
            onCheckChange = onSelectPanel
        })
    end

    logoutButton:destroy()
    gameRootPanel:destroy()
    Keybind.delete("Movement", "Stop All Actions")
    Keybind.delete("Misc", "Logout")
    Keybind.delete("UI", "Clear All Texts")
end

function onGameStart()
    show()
    updateSidePanelButtons()
    applyMobileMargins()
end

function onGameEnd()
    npcConversations = {}
    hide()
end

-- Logout queues deferred work (setupViewMode's addEvent, the console's focus
-- chain) that can focus a widget inside this panel a frame after the character
-- list took focus. focusChild does not check visibility, so the hidden panel
-- became the root's focused child and every key -- Enter on the character list
-- included -- went down into it until a click moved focus back. Deferred so the
-- refocus does not run inside the focusChild call that triggered it.
function onRootPanelFocusChange(widget, focused)
    if not focused or g_game.isOnline() then
        return
    end
    addEvent(function()
        if g_game.isOnline() or not gameRootPanel or not gameRootPanel:isFocused() then
            return
        end
        if CharacterList and CharacterList.isVisible() then
            CharacterList.focus()
        elseif EnterGame and EnterGame.focus then
            EnterGame.focus()
        end
    end)
end

local KEYBOARD_WINDOW_CLASSES = {
    UIWindow = true,
    UIMiniWindow = true,
    UIMessageBox = true,
    UIInputBox = true,
    UIPopupMenu = true,
    UIPopupScrollMenu = true,
    UITextEdit = true
}

local function wantsKeyboard(widget)
    if KEYBOARD_WINDOW_CLASSES[widget:getClassName()] then
        return true
    end
    for _, child in ipairs(widget:recursiveGetChildren()) do
        if child:getClassName() == 'UITextEdit' and child:isVisible() then
            return true
        end
    end
    return false
end

-- The walk keys are bound on this panel, so they work only while it is the
-- root's focused child. A root-level window that is hidden or destroyed while
-- focused (the NPC trade window, any dialog) hands focus to the topmost visible
-- root child instead, and that is often a HUD widget that takes no keys -- the
-- player could not walk until a click on the map focused this panel again.
-- Mouse focus is left alone: a click is the player choosing.
function onRootChildFocusChange(root, focused, unfocused, reason)
    if reason == MouseFocusReason or focused == gameRootPanel then
        return
    end
    addEvent(function()
        if not g_game.isOnline() or not gameRootPanel or not gameRootPanel:isVisible() or
            gameRootPanel:isFocused() then
            return
        end
        local current = rootWidget:getFocusedChild()
        if current and current:isVisible() and wantsKeyboard(current) then
            return
        end
        gameRootPanel:focus()
    end)
end

function show()
    connect(g_app, {
        onClose = tryExit
    })
    modules.client_background.hide()
    gameRootPanel:show()
    gameRootPanel:focus()
    gameMapPanel:followCreature(g_game.getLocalPlayer())

    updateStretchShrink()
    logoutButton:setTooltip(tr('Logout'))

    if g_platform.isMobile() then
        mobileConfig.mobileWidthJoystick = modules.game_joystick.getPanel():getWidth()
        mobileConfig.mobileWidthShortcuts = modules.game_shortcuts.getPanel():getWidth()
        mobileConfig.mobileHeightJoystick = modules.game_joystick.getPanel():getHeight()
        mobileConfig.mobileHeightShortcuts = modules.game_shortcuts.getPanel():getHeight()
    end

    setupViewMode(0)
    setupViewMode(savedViewMode())
    -- Ensure normal floor animation behavior even if old settings persisted.
    gameMapPanel:setFloorViewMode(0)

    -- connect, not assignment: the map panel may already have a geometry
    -- handler, and connect composes rather than replacing it.
    connect(gameMapPanel, { onGeometryChange = enforceExtendedView })
    enforceExtendedView()

    addEvent(function()
        -- Mode 2 (the enlarged 27x15 view) depends on setLimitVisibleRange(true)
        -- staying set -- that's what locks the 27x15 ratio the widget uses when
        -- it recomputes visible tile count on resize; without it, it falls back
        -- to the real window aspect ratio and the view silently shrinks. This
        -- callback used to always run and stomp that back to false right after
        -- setupViewMode(2) set it (limitedZoom is never actually set true
        -- anywhere in this codebase, so the branch below was permanently a
        -- no-op guard). Whether that landed before or after the widget's next
        -- resize pass baked the ratio in was a timing race -- cold start
        -- (first login, many competing init events) usually lost the race
        -- harmlessly; a warm relog (fewer competing events) usually won it,
        -- shrinking the view back to the default the very next login.
        if currentViewMode >= VIEW_FULLSCREEN then
            return
        end

        if not limitedZoom or g_game.isGM() then
            gameMapPanel:setMaxZoomOut(513)
            gameMapPanel:setLimitVisibleRange(false)
        else
            gameMapPanel:setMaxZoomOut(11)
            gameMapPanel:setLimitVisibleRange(true)
        end
    end)

    -- Mode 2's applyExtendedViewLayout(true) -> modules.game_mainpanel.
    -- toggleExtendedViewButtons(true) (called via addEvent above, so on the
    -- NEXT tick) relocates every button currently sitting in the mainpanel's
    -- options/specials panels into the top menu's button row, then hides the
    -- now-empty mainpanel container. That's a one-shot sweep of whatever
    -- exists at that moment -- any button another module's onGameStart
    -- creates AFTER it (e.g. game_cyclopedia's mainpanel button) never gets
    -- relocated: it's stuck inside the now-hidden container, permanently
    -- invisible for the rest of that login. Whether a given button's
    -- creation lands before or after that one addEvent tick is a timing
    -- race, not something guaranteed by module load order -- cold start
    -- (first login, many competing init events) tends to lose it, a warm
    -- relog tends to win it, matching the exact symptom this was chasing
    -- (bestiary/bosstiary/etc. mainpanel buttons missing only on first
    -- login). Re-running the same relocation once more, well after other
    -- modules' onGameStart calls have had time to run, is a safe no-op for
    -- buttons already moved (they're no longer children of the options/
    -- specials panels by then) and catches any stragglers.
    scheduleEvent(function()
        if currentViewMode >= VIEW_FULLSCREEN then
            modules.game_mainpanel.toggleExtendedViewButtons(true)

            -- Backstop only, and normally a no-op now.
            --
            -- What this used to repair was updateStretchShrink knocking the map
            -- to 25x19 from gameRootPanel.onGeometryChange while mode 2 was
            -- active; it now leaves extended view alone. The repair happening
            -- half a second late is what made the first second of every login
            -- look zoomed in, since a narrower view means bigger tiles.
            --
            -- Kept because it is free -- enforceExtendedView returns immediately
            -- once the dimension already reads 29x15 -- and because it still
            -- covers anything else that reshapes the view without resizing the
            -- map widget, which is the case gameMapPanel.onGeometryChange
            -- cannot see: setVisibleDimension changes no rect, so it fires no
            -- geometry event.
            enforceExtendedView()
        end
    end, 500)
end

function hide()
    disconnect(gameMapPanel, { onGeometryChange = enforceExtendedView })

    -- No setupViewMode(0) here: show() runs 0 then the saved mode at the next login anyway.
    -- Leaving extended view resizes the map, and the resize queues a fresh,
    -- black framebuffer on the render thread at once. The map is never drawn
    -- again once offline, and the rest of onGameEnd keeps the event thread
    -- from rebuilding the UI for a few hundred ms, so the old game UI showed
    -- over a black map until the login screen finally covered it.

    disconnect(g_app, {
        onClose = tryExit
    })
    logoutButton:setTooltip(tr('Exit'))

    if logoutWindow then
        logoutWindow:destroy()
        logoutWindow = nil
    end
    if exitWindow then
        exitWindow:destroy()
        exitWindow = nil
    end
    if countWindow then
        countWindow:destroy()
        countWindow = nil
    end
    gameRootPanel:hide()
    modules.client_background.show()
end

function save()
    local settings = {}
    settings.splitterMarginBottom = splitterMarginOutside or bottomSplitter:getMarginBottom()
    g_settings.setNode('game_interface', settings)
end

function load()
    local settings = g_settings.getNode('game_interface')
    if settings then
        if settings.splitterMarginBottom then
            bottomSplitter:setMarginBottom(settings.splitterMarginBottom)
        end
    end
end

function onLoginAdvice(message)
    displayInfoBox(tr('For Your Information'), message)
end

function forceExit()
    g_game.cancelLogin()
    scheduleEvent(exit, 10)
    return true
end

function tryExit()
    if exitWindow then
        return true
    end

    local exitFunc = function()
        g_game.safeLogout()
        forceExit()
    end
    local logoutFunc = function()
        g_game.safeLogout()
        exitWindow:destroy()
        exitWindow = nil
    end
    local cancelFunc = function()
        exitWindow:destroy()
        exitWindow = nil
    end

    exitWindow = displayGeneralBox(tr('Exit'), tr(
            'If you shut down the program, your character might stay in the game.\nClick on \'Logout\' to ensure that you character leaves the game properly.\nClick on \'Exit\' if you want to exit the program without logging out your character.'),
        {
            {
                text = tr('Force Exit'),
                callback = exitFunc
            },
            {
                text = tr('Logout'),
                callback = logoutFunc
            },
            {
                text = tr('Cancel'),
                callback = cancelFunc
            },
            anchor = AnchorHorizontalCenter
        }, logoutFunc, cancelFunc)

    return true
end

function tryLogout(prompt)
    if type(prompt) ~= 'boolean' then
        prompt = true
    end
    if not g_game.isOnline() then
        exit()
        return
    end

    if logoutWindow then
        return
    end

    local msg, yesCallback
    if not g_game.isConnectionOk() then
        msg =
        'Your connection is failing, if you logout now your character will be still online, do you want to force logout?'

        yesCallback = function()
            g_game.forceLogout()
            if logoutWindow then
                logoutWindow:destroy()
                logoutWindow = nil
            end
        end
    else
        msg = 'Are you sure you want to logout?'

        yesCallback = function()
            g_game.safeLogout()
            if logoutWindow then
                logoutWindow:destroy()
                logoutWindow = nil
            end
        end
    end

    local noCallback = function()
        logoutWindow:destroy()
        logoutWindow = nil
    end

    if prompt then
        logoutWindow = displayGeneralBox(tr('Logout'), tr(msg), {
            {
                text = tr('Yes'),
                callback = yesCallback
            },
            {
                text = tr('No'),
                callback = noCallback
            },
            anchor = AnchorHorizontalCenter
        }, yesCallback, noCallback)
    else
        yesCallback()
    end
end

-- Puts the chat back where its anchors would have put it.
--
-- applyExtendedViewLayout breaks the chat's left and right anchors so the
-- panel can be dragged, leaving only the bottom one. Resizing the window under
-- it -- a fullscreen toggle -- therefore leaves it holding the x and width it
-- had at the old size, and bindRectToParent clamps that into the corner of the
-- new one. With dragging switched off there is then no way to get it back.
--
-- bottomSplitter is the reference rather than the parent because it is what
-- the normal view anchors the chat to (gameinterface.otui:228), so it already
-- accounts for the side panels whether they are showing or not.
local function resetExtendedChatPosition()
    if not isExtendedViewActive or g_platform.isMobile() then
        return
    end

    if not gameBottomPanel or gameBottomPanel:isDestroyed() then
        return
    end

    local splitter = gameRootPanel and gameRootPanel:getChildById('bottomSplitter')
    if not splitter then
        return
    end

    gameBottomPanel:setWidth(splitter:getWidth())
    gameBottomPanel:setX(splitter:getX())

    -- The right edge's drag limit was set from the panel width when extended
    -- view was entered, so a new window size makes the old number wrong.
    local rightBorder = gameBottomPanel:getChildById('rightResizeBorder')
    if rightBorder then
        rightBorder:setMaximum(gameBottomPanel:getWidth())
    end
end

function updateStretchShrink()
    local clientOptions = modules.client_options
    -- Never in extended view, which enforceExtendedView pins. Running there
    -- from gameRootPanel.onGeometryChange during login used to reshape the view
    -- before the 500ms re-assert at the end of show() put it back, because
    -- setVisibleDimension does not resize the map widget and so never triggers
    -- the gameMapPanel geometry handler that would have caught it sooner.
    if currentViewMode < VIEW_FULLSCREEN and clientOptions and clientOptions.getOption
        and clientOptions.getOption('dontStretchShrink') and not alternativeView then
        gameMapPanel:setVisibleDimension(VIEW_DIMENSION)
    end
    -- Update action bar layout when window geometry changes
    if modules.game_actionbar and modules.game_actionbar.updateVisibleWidgetsExternal then
        addEvent(function()
            modules.game_actionbar.updateVisibleWidgetsExternal()
        end)
    end

    -- Deferred: the splitter needs its own new geometry before the chat can be
    -- lined up with it, and this handler runs while the resize is still
    -- propagating.
    addEvent(resetExtendedChatPosition)
end

local targetCursorActive = false

local function restoreTargetCursor()
    if not targetCursorActive then
        return
    end

    -- Unlock before popping: popCursor has to be able to set the cursor back.
    --
    -- Both callers of this are in onMouseGrabberRelease, so the crosshair is
    -- released by a mouse click and by nothing else -- left uses the item,
    -- right cancels. Hovering a button, a text field, a splitter or the chat
    -- input cannot touch it while the lock is held.
    g_mouse.unlockCursor()
    g_mouse.popCursor('target')
    targetCursorActive = false
end

local function setTargetCursor()
    -- Refresh the previous target state before starting a new action.
    restoreTargetCursor()

    g_mouse.pushCursor('target')
    -- After the push, so the push itself is not blocked by the lock.
    g_mouse.lockCursor()
    targetCursorActive = true
end

function onMouseGrabberRelease(self, mousePosition, mouseButton)
    if selectedThing == nil then
        restoreTargetCursor()
        self:ungrabMouse()
        return false
    end

    if mouseButton == MouseLeftButton then
        local clickedWidget =
            gameRootPanel:recursiveGetChildByPos(
                mousePosition,
                false
            )

        if clickedWidget then
            if selectedType == 'use' then
                onUseWith(clickedWidget, mousePosition)
            elseif selectedType == 'trade' then
                onTradeWith(clickedWidget, mousePosition)
            end
        end
    end

    selectedThing = nil
    selectedType = nil

    restoreTargetCursor()
    self:ungrabMouse()

    return true
end

function onUseWith(clickedWidget, mousePosition)
    if clickedWidget:getClassName() == 'UIGameMap' then
        local tile = clickedWidget:getTile(mousePosition)
        if tile then
            if selectedThing:isFluidContainer() or selectedThing:isMultiUse() then
                -- true: aim at the creature the crosshair is drawn over, which for one mid-step
                -- is not yet the tile it belongs to. See UIGameMap:onMouseRelease.
                g_game.useWith(selectedThing, tile:getTopMultiUseThing(true))
            else
                g_game.useWith(selectedThing, tile:getTopUseThing())
            end
        end
    elseif clickedWidget:getClassName() == 'UIItem' and not clickedWidget:isVirtual() then
        g_game.useWith(selectedThing, clickedWidget:getItem())
    elseif clickedWidget:getClassName() == 'UICreatureButton' then
        local creature = clickedWidget:getCreature()
        if creature then
            g_game.useWith(selectedThing, creature)
        end
    end
end

function onTradeWith(clickedWidget, mousePosition)
    if clickedWidget:getClassName() == 'UIGameMap' then
        local tile = clickedWidget:getTile(mousePosition)
        if tile then
            g_game.requestTrade(selectedThing, tile:getTopCreature(true))
        end
    elseif clickedWidget:getClassName() == 'UICreatureButton' then
        local creature = clickedWidget:getCreature()
        if creature then
            g_game.requestTrade(selectedThing, creature)
        end
    end
end

function startUseWith(thing)
    if not thing then
        return
    end

    if g_ui.isMouseGrabbed() then
        if selectedThing then
            selectedThing = thing
            selectedType = 'use'
            setTargetCursor()
        end

        return
    end

    selectedType = 'use'
    selectedThing = thing

    mouseGrabberWidget:grabMouse()
    setTargetCursor()
end

function startTradeWith(thing)
    if not thing then
        return
    end

    if g_ui.isMouseGrabbed() then
        if selectedThing then
            selectedThing = thing
            selectedType = 'trade'
            setTargetCursor()
        end

        return
    end

    selectedType = 'trade'
    selectedThing = thing

    mouseGrabberWidget:grabMouse()
    setTargetCursor()
end

function isMenuHookCategoryEmpty(category)
    if category then
        for _, opt in pairs(category) do
            if opt then
                return false
            end
        end
    end
    return true
end

function addMenuHook(category, name, callback, condition, shortcut)
    if not hookedMenuOptions[category] then
        hookedMenuOptions[category] = {}
    end
    hookedMenuOptions[category][name] = {
        callback = callback,
        condition = condition,
        shortcut = shortcut
    }
end

function removeMenuHook(category, name)
    if not name then
        hookedMenuOptions[category] = {}
    else
        hookedMenuOptions[category][name] = nil
    end
end

-- The multi-tools (server ids 10511-10516) are containers on the server but not
-- in Tibia.dat, so a click still starts "Use with ..."; Open is offered by id.
local TOOL_CONTAINER_IDS = {[9594] = true, [9595] = true, [9596] = true, [9597] = true, [9598] = true, [9599] = true}

function createThingMenu(menuPosition, lookThing, useThing, creatureThing)
    if not g_game.isOnline() then
        return
    end

    local menu = g_ui.createWidget('PopupMenu')
    menu:setGameMenu(true)

    local classic = modules.client_options.getOption('classicControl')
    local smartLeftClick = modules.client_options.getOption('smartLeftClick')
    local mobile = g_platform.isMobile()
    local shortcut = nil

    if not classic and not mobile and not smartLeftClick then
        shortcut = '(Shift)'
    else
        shortcut = nil
    end
    if lookThing then
        menu:addOption(tr('Look'), function()
            g_game.look(lookThing)
        end, shortcut)
        local clientVersion = g_game.getClientVersion()
        local canInspect = lookThing:isItem() and not lookThing:isNotMoveable() and lookThing:isPickupable()
        if clientVersion >= 1281 and modules.game_inspect and (lookThing:isCreature() or canInspect) then
            menu:addOption(tr('Inspect'), function()
                if lookThing:isCreature() then
                    g_game.inspectCharacter(lookThing:getId(), InspectCreaturesTypes.INSPECT_CREATURE)
                elseif canInspect then
                    local pos = lookThing:getPosition()
                    if pos and pos:isValid() then
                        g_game.inspectionNormalObject(pos)
                    else
                        g_game.inspectionObject(InspectObjectTypes.INSPECT_CYCLOPEDIA, lookThing:getId())
                    end
                end
            end, shortcut)
        end
        if clientVersion >= 1310 and canInspect and modules.game_cyclopedia and lookThing:getCyclopediaType() > 0 then
            menu:addOption(tr('Cyclopedia'), function()
                modules.game_cyclopedia.Cyclopedia.openItem(lookThing:getId())
            end, shortcut)
        end
        if clientVersion >= 1511 and modules.game_proficiency and lookThing:getProficiencyId() > 0 then
            menu:addOption(tr("Weapon Proficiency"), function()
                modules.game_proficiency.requestOpenWindow(lookThing)
            end, shortcut)
        end
    end

    if not classic and not mobile then
        shortcut = '(Ctrl)'
    else
        shortcut = nil
    end

    -- Open sits directly under Look: opening is what a right-click on a bag is
    -- almost always for, so the item-management rows go below it.
    if useThing and (useThing:isContainer() or (useThing:isItem() and TOOL_CONTAINER_IDS[useThing:getId()])) then
        if useThing:getParentContainer() then
            menu:addOption(tr('Open'), function()
                g_game.open(useThing, useThing:getParentContainer())
            end, shortcut)
            menu:addOption(tr('Open in new window'), function()
                g_game.open(useThing)
            end)
        else
            menu:addOption(tr('Open'), function()
                g_game.open(useThing)
            end, shortcut)
        end
    end

    -- Autoloot keys its list by SERVER item id and a Thing only carries a
    -- client id, so the module answers canAutoloot for the items its catalog
    -- can bridge -- the row is absent for the rest, never dead.
    if lookThing and modules.game_autoloot and modules.game_autoloot.canAutoloot(lookThing) then
        menu:addOption(modules.game_autoloot.getAutolootMenuLabel(lookThing), function()
            modules.game_autoloot.toggleAutoloot(lookThing)
        end)
    end

    -- Sends a bag or a single stackable item to the server, which moves it --
    -- for a bag, every stackable in it and in bags inside it -- into the
    -- stackable depot. Only offered on something you carry while standing at a
    -- locker; the server checks both.
    if lookThing and modules.game_stackabledepot and modules.game_stackabledepot.canStow(lookThing) then
        menu:addOption(modules.game_stackabledepot.getStowLabel(lookThing), function()
            modules.game_stackabledepot.stow(lookThing)
        end)
    end

    -- Server-side lock: a protected item is invisible to shop NPCs, cannot be
    -- taken by a script, and survives water, dustbins and lava. Moving it around
    -- is deliberately still allowed.
    if lookThing and modules.game_protect and modules.game_protect.canProtect(lookThing) then
        menu:addOption(modules.game_protect.getMenuLabel(lookThing), function()
            modules.game_protect.toggle(lookThing)
        end)
    end

    if useThing then
        if not useThing:isContainer() then
            if useThing:isMultiUse() then
                menu:addOption(tr('Use with ...'), function()
                    startUseWith(useThing)
                end, shortcut)
            else
                menu:addOption(tr('Use'), function()
                    g_game.use(useThing)
                end, shortcut)
            end
        end

        if useThing:isRotateable() then
            menu:addOption(tr('Rotate'), function()
                g_game.rotate(useThing)
            end)
        end

        local plotPos = useThing:getPosition()
        local packOpcode = nil
        if plotPos and plotPos.x ~= 0xffff then
            local key = groundKey(plotPos)
            packOpcode = (plotTiles[key] and PLOTS_OPCODE) or (rugTiles[key] and RUGS_OPCODE) or nil
        end
        if packOpcode then
            menu:addOption(tr('Pack'), function()
                local protocol = g_game.getProtocolGame()
                if protocol then
                    protocol:sendExtendedOpcode(packOpcode, 'pack|' .. plotPos.x .. '|' .. plotPos.y .. '|' .. plotPos.z)
                end
            end)
        end

        local onWrapItem = function()
            g_game.wrap(useThing)
        end
        if useThing:isWrapable() then
            menu:addOption(tr('Wrap'), onWrapItem)
        end
        if useThing:isUnwrapable() then
            menu:addOption(tr('Unwrap'), onWrapItem)
        end

        if g_game.getFeature(GameBrowseField) and useThing and useThing:getPosition() and useThing:getPosition().x ~= 0xffff then
            menu:addOption(tr('Browse Field'), function()
                g_game.browseField(useThing:getPosition())
            end)
        end
        if useThing:isLyingCorpse() and g_game.getFeature(GameThingQuickLoot) and modules.game_quickloot and useThing:getPosition().x ~= 0xffff then
            menu.addOption(menu, tr("Loot corpse"), function()
                g_game.sendQuickLoot(1, useThing)
            end)
        end
    end

    if lookThing and not lookThing:isCreature() and not lookThing:isNotMoveable() and lookThing:isPickupable() then
        menu:addSeparator()
        menu:addOption(tr('Trade with ...'), function()
            startTradeWith(lookThing)
        end)
    end

    if lookThing then
        local parentContainer = lookThing:getParentContainer()
        if parentContainer and parentContainer:hasParent() then
            menu:addOption(tr('Move up'), function()
                g_game.moveToParentContainer(lookThing, lookThing:getCount())
            end)
        end
    end

    if creatureThing then
        local localPlayer = g_game.getLocalPlayer()
        menu:addSeparator()

        if creatureThing:isLocalPlayer() then
            menu:addOption(tr(g_game.getClientVersion() >= 1000 and "Customise Character" or "Set Outfit"), function()
                g_game.requestOutfit()
            end)

            if g_game.getFeature(GamePrey) then
                menu:addOption(tr('Prey Dialog'), function()
                    modules.game_prey.show()
                end)
            end

            if g_game.getFeature(GamePlayerMounts) then
                if not localPlayer:isMounted() then
                    menu:addOption(tr('Mount'), function()
                        localPlayer:mount()
                    end)
                else
                    menu:addOption(tr('Dismount'), function()
                        localPlayer:dismount()
                    end)
                end
            end

            if creatureThing:isPartyMember() then
                if creatureThing:isPartyLeader() then
                    if creatureThing:isPartySharedExperienceActive() then
                        menu:addOption(tr('Disable Shared Experience'), function()
                            g_game.partyShareExperience(false)
                        end)
                    else
                        menu:addOption(tr('Enable Shared Experience'), function()
                            g_game.partyShareExperience(true)
                        end)
                    end
                end
                menu:addOption(tr('Leave Party'), function()
                    g_game.partyLeave()
                end)
            end
        else
            local localPosition = localPlayer:getPosition()
            if not classic and not mobile then
                shortcut = '(Alt)'
            else
                shortcut = nil
            end
            if creatureThing:getPosition().z == localPosition.z then
                if creatureThing:isNpc() then
                    menu:addOption(tr('Talk'), function()
                        g_game.talk("hi")
                    end)
                end

                if g_game.getAttackingCreature() ~= creatureThing then
                    menu:addOption(tr('Attack'), function()
                        g_game.attack(creatureThing)
                    end, shortcut)
                else
                    menu:addOption(tr('Stop Attack'), function()
                        g_game.cancelAttack()
                    end, shortcut)
                end

                if g_game.getFollowingCreature() ~= creatureThing then
                    menu:addOption(tr('Follow'), function()
                        g_game.follow(creatureThing)
                    end)
                else
                    menu:addOption(tr('Stop Follow'), function()
                        g_game.cancelFollow()
                    end)
                end
            end

            if creatureThing:isPlayer() then
                menu:addSeparator()
                local creatureName = creatureThing:getName()
                menu:addOption(tr('Message to %s', creatureName), function()
                    g_game.openPrivateChannel(creatureName)
                end)
                if modules.game_console.getOwnPrivateTab() then
                    menu:addOption(tr('Invite to private chat'), function()
                        g_game.inviteToOwnChannel(creatureName)
                    end)
                    menu:addOption(tr('Exclude from private chat'), function()
                        g_game.excludeFromOwnChannel(creatureName)
                    end) -- [TODO] must be removed after message's popup labels been implemented
                end
                if not localPlayer:hasVip(creatureName) then
                    menu:addOption(tr('Add to VIP list'), function()
                        g_game.addVip(creatureName)
                    end)
                end

                if modules.game_console.isIgnored(creatureName) then
                    menu:addOption(tr('Unignore') .. ' ' .. creatureName, function()
                        modules.game_console.removeIgnoredPlayer(creatureName)
                    end)
                else
                    menu:addOption(tr('Ignore') .. ' ' .. creatureName, function()
                        modules.game_console.addIgnoredPlayer(creatureName)
                    end)
                end

                local localPlayerShield = localPlayer:getShield()
                local creatureShield = creatureThing:getShield()

                if localPlayerShield == ShieldNone or localPlayerShield == ShieldWhiteBlue then
                    if creatureShield == ShieldWhiteYellow then
                        menu:addOption(tr('Join %s\'s Party', creatureThing:getName()), function()
                            g_game.partyJoin(creatureThing:getId())
                        end)
                    else
                        menu:addOption(tr('Invite to Party'), function()
                            g_game.partyInvite(creatureThing:getId())
                        end)
                    end
                elseif localPlayerShield == ShieldWhiteYellow then
                    if creatureShield == ShieldWhiteBlue then
                        menu:addOption(tr('Revoke %s\'s Invitation', creatureThing:getName()), function()
                            g_game.partyRevokeInvitation(creatureThing:getId())
                        end)
                    end
                elseif localPlayerShield == ShieldYellow or localPlayerShield == ShieldYellowSharedExp or
                    localPlayerShield == ShieldYellowNoSharedExpBlink or localPlayerShield == ShieldYellowNoSharedExp then
                    if creatureShield == ShieldWhiteBlue then
                        menu:addOption(tr('Revoke %s\'s Invitation', creatureThing:getName()), function()
                            g_game.partyRevokeInvitation(creatureThing:getId())
                        end)
                    elseif creatureShield == ShieldBlue or creatureShield == ShieldBlueSharedExp or creatureShield ==
                        ShieldBlueNoSharedExpBlink or creatureShield == ShieldBlueNoSharedExp then
                        menu:addOption(tr('Pass Leadership to %s', creatureThing:getName()), function()
                            g_game.partyPassLeadership(creatureThing:getId())
                        end)
                    else
                        menu:addOption(tr('Invite to Party'), function()
                            g_game.partyInvite(creatureThing:getId())
                        end)
                    end
                end
            end
        end

        if modules.game_ruleviolation.hasWindowAccess() and creatureThing:isPlayer() then
            menu:addSeparator()
            menu:addOption(tr('Rule Violation'), function()
                modules.game_ruleviolation.show(creatureThing:getName())
            end)
        end

        menu:addSeparator()
        menu:addOption(tr('Copy Name'), function()
            g_window.setClipboardText(creatureThing:getName())
        end)
    end

    -- hooked menu options
    for _, category in pairs(hookedMenuOptions) do
        if not isMenuHookCategoryEmpty(category) then
            menu:addSeparator()
            for name, opt in pairs(category) do
                if opt and opt.condition(menuPosition, lookThing, useThing, creatureThing) then
                    menu:addOption(name, function()
                        opt.callback(menuPosition, lookThing, useThing, creatureThing)
                    end, opt.shortcut)
                end
            end
        end
    end

    if g_game.getFeature(GameThingQuickLoot) and modules.game_quickloot and lookThing and not lookThing:isCreature() and lookThing:isPickupable() then
        local quickLoot = modules.game_quickloot.QuickLoot
        menu.addSeparator(menu)

        if lookThing:isContainer() then
            menu.addOption(menu, tr("Manage Loot Containers"), function()
                quickLoot.toggle()
            end)
        end

        local lootExists = quickLoot.lootExists(lookThing:getId())
        local optionText = lootExists and "Remove from" or "Add to"
        local actionFunction = lootExists and quickLoot.removeLootList or quickLoot.addLootList

        menu.addOption(menu, tr(optionText .. " loot list"), function()
            actionFunction(lookThing:getId())
        end)
    end

    if g_game.getClientVersion() >= 1410 then
        if lookThing and not lookThing:isCreature() and not lookThing:isNotMoveable() and lookThing:isPickupable() then
            local player = g_game.getLocalPlayer()
            if player and player:isSupplyStashAvailable() then
                local itemTier = lookThing:getTier() or 0
                if itemTier <= 0 then
                    menu:addSeparator()
                    menu:addOption(tr("Stow"), function()
                        stashItem(lookThing)
                    end)
                    menu:addOption(tr("Stow all items of this type"), function()
                        g_game.stashStowItem(lookThing:getPosition(), lookThing:getId(), 0,
                            lookThing:getStackPos(), 2)
                    end)

                    local isContainer = lookThing:isContainer()
                    if isContainer then
                        menu:addOption(tr('Stow container\'s content'), function()
                            g_game.stashStowItem(lookThing:getPosition(), lookThing:getId(), 0,
                                lookThing:getStackPos(), 1)
                        end)
                    end
                end
            end
        end
    end

    -- Only for something on the map: a carried item's position is x 0xffff.
    local markThing = lookThing or useThing or creatureThing
    local markPos = markThing and markThing:getPosition()
    if markPos and modules.client_options.getOption('contextMenuCreateMark') and markPos.x ~= 0xffff and modules.game_minimap and modules.game_minimap.canCreateMark(markPos) then
        menu:addSeparator()
        menu:addOption(tr('Create mark'), function()
            modules.game_minimap.createMark(markPos)
        end)
    end

    menu:display(menuPosition)
end

function processMouseAction(menuPosition, mouseButton, autoWalkPos, lookThing, useThing, creatureThing, attackCreature)
    local keyboardModifiers = g_keyboard.getModifiers()

    -- Both mouse buttons at once is a look, in every control mode. The button being
    -- released still reads as pressed here -- its state is cleared a dispatcher pass
    -- later (win32window.cpp WM_LBUTTONUP/WM_RBUTTONUP) -- so testing the OTHER button
    -- is what makes this a real two-button click. Modifier combos fall through, which
    -- leaves Classic Control's own shift/ctrl handling of the gesture untouched.
    if lookThing and keyboardModifiers == KeyboardNoModifier and not g_platform.isMobile() and
        ((g_mouse.isPressed(MouseLeftButton) and mouseButton == MouseRightButton) or
            (g_mouse.isPressed(MouseRightButton) and mouseButton == MouseLeftButton)) then
        g_game.look(lookThing)
        return true
    end

    local smartLeftClick = modules.client_options.getOption('smartLeftClick')
    local classicControls = modules.client_options.getOption('classicControl')
    local contextUseThing = useThing

    -- Bare ground/border tiles always resolve to a non-nil "useThing" (the
    -- ground item itself), which made clicking on empty floor try to "use"
    -- the floor instead of walking to it. The server only accepts use
    -- requests within 1 tile and silently ignores them otherwise, so treat
    -- plain ground as "nothing to use" and let the click fall back to
    -- walking/autowalk instead.
    if useThing and not useThing:isContainer() and not useThing:isLyingCorpse() and
        not useThing:isMultiUse() and not useThing:isForceUse() and
        (useThing:isGround() or useThing:isGroundBorder()) and
        not usableGrounds[groundKey(useThing:getPosition())] then
        useThing = nil
    end

    -- EITHER button under Ctrl opens the context menu, decided here ahead of the
    -- control-mode branches so the gesture means the same thing in regular,
    -- smart-click and every Classic Control loot mode. isPrimaryModifierOnly
    -- excludes Alt, which is what leaves Ctrl+Alt+Left to item-share (uiitem.lua).
    local contextMenuClick = (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) and
        g_keyboard.isPrimaryModifierOnly(keyboardModifiers)

    -- Ctrl+Right on something stashable while standing at a locker stashes it,
    -- or banks it when it is a coin stack (the server decides which). Anywhere
    -- else, and for anything else, it opens the menu as below; Ctrl+Left always does.
    if contextMenuClick and mouseButton == MouseRightButton and lookThing and
        modules.game_stackabledepot and modules.game_stackabledepot.quickStash(lookThing) then
        return true
    end

    -- A player standing on bare ground has no useThing after the ground
    -- filtering above. Handle the click from the creature itself so the player
    -- context menu works in every control/loot mode.
    if creatureThing and creatureThing:isPlayer() and contextMenuClick then
        createThingMenu(menuPosition, lookThing, useThing, creatureThing)
        return true
    end

    -- Keep bare ground available to the explicit context menu even though it
    -- must remain filtered from normal right-click use/autowalk handling.
    if contextMenuClick and (lookThing or contextUseThing or creatureThing) then
        createThingMenu(menuPosition, lookThing, contextUseThing, creatureThing)
        return true
    end

    -- Ahead of the control-mode branches, where Shift+Left is a look and
    -- Shift+Right a look, open or quickloot by mode; whichever button the
    -- option picks opens here, and the other keeps that behaviour. A backpack
    -- is a container the player carries: chests, boxes and corpses are
    -- pickupable in the item data too, so isPickupable cannot tell them apart.
    local newWindowButton = modules.client_options.getOption('shiftRightClickOpensNewWindow') and MouseRightButton or
        MouseLeftButton
    if useThing and (useThing:isContainer() or useThing:isLyingCorpse()) and mouseButton == newWindowButton and
        keyboardModifiers == KeyboardShiftModifier then
        local carried = useThing:getPosition().x == 0xffff
        local option = carried and 'shiftClickOpensNewWindow' or 'shiftClickOpensFixedContainers'
        if modules.client_options.getOption(option) then
            g_game.open(useThing)
            return true
        end
    end

    -- Classic controls: right-click on NPC says "hi"
    if creatureThing and creatureThing:isNpc() and mouseButton == MouseRightButton and 
    keyboardModifiers == KeyboardNoModifier then
        -- In classic controls, always allow NPC interaction
        -- In non-classic controls, check the talkOnRightClick option
        if classicControls or modules.client_options.getOption('talkOnRightClick') then
            local player = g_game.getLocalPlayer()
            if player then
                local playerPos = player:getPosition()
                local npcPos = creatureThing:getPosition()
                if playerPos.z == npcPos.z then
                    local dist = math.max(math.abs(playerPos.x - npcPos.x), math.abs(playerPos.y - npcPos.y))
                    if dist <= 3 then
                        talkToNpc(creatureThing)
                        return true
                    end
                end
            end
        end
    end

    if g_platform.isMobile() then
        if mouseButton == MouseRightButton then
            createThingMenu(menuPosition, lookThing, useThing, creatureThing)
            return true
        end
        local shortcut = modules.game_shortcuts.getShortcut()
        if shortcut == "look" then
            if lookThing then
                modules.game_shortcuts.resetShortcuts()
                g_game.look(lookThing)
                return true
            end
            return true
        elseif shortcut == "use" then
            if useThing then
                modules.game_shortcuts.resetShortcuts()
                if useThing:isContainer() then
                    if useThing:getParentContainer() then
                        g_game.open(useThing, useThing:getParentContainer())
                    else
                        g_game.open(useThing)
                    end
                    return true
                elseif useThing:isMultiUse() then
                    startUseWith(useThing)
                    return true
                else
                    g_game.use(useThing)
                    return true
                end
            end
            return true
        elseif shortcut == "attack" then
            if attackCreature and attackCreature ~= player then
                modules.game_shortcuts.resetShortcuts()
                g_game.attack(attackCreature)
                return true
            elseif creatureThing and creatureThing ~= player and autoWalkPos and creatureThing:getPosition().z == autoWalkPos.z then
                modules.game_shortcuts.resetShortcuts()
                g_game.attack(creatureThing)
                return true
            end
            return true
        elseif shortcut == "follow" then
            if attackCreature and attackCreature ~= player then
                modules.game_shortcuts.resetShortcuts()
                g_game.follow(attackCreature)
                return true
            elseif creatureThing and creatureThing ~= player and autoWalkPos and creatureThing:getPosition().z == autoWalkPos.z then
                modules.game_shortcuts.resetShortcuts()
                g_game.follow(creatureThing)
                return true
            end
            return true
        elseif not autoWalkPos and useThing then
            createThingMenu(menuPosition, lookThing, useThing, creatureThing)
            return true
        end
    elseif not modules.client_options.getOption('classicControl') then
        local smartLeftClick = modules.client_options.getOption('smartLeftClick')

        if smartLeftClick and mouseButton == MouseLeftButton and keyboardModifiers == KeyboardNoModifier then
            local player = g_game.getLocalPlayer()

            -- Handle NPCs first - they should not be attacked
            if creatureThing and creatureThing:isNpc() then
                local playerPos = player:getPosition()
                local npcPos = creatureThing:getPosition()
                if playerPos.z == npcPos.z then
                    local dist = math.max(math.abs(playerPos.x - npcPos.x), math.abs(playerPos.y - npcPos.y))
                    if dist <= 3 then
                        g_game.talk("hi")
                        return true
                    end
                end
            end

            -- Handle creature attacks (but not NPCs)
            if attackCreature and attackCreature ~= player and not attackCreature:isNpc() then
                g_game.attack(attackCreature)
                return true
            elseif creatureThing and creatureThing ~= player and not creatureThing:isNpc() and autoWalkPos and creatureThing:getPosition().z == autoWalkPos.z then
                g_game.attack(creatureThing)
                return true
            elseif useThing then
                -- Handle interactive items first, without looking at them
                if useThing:isUsable() then
                    -- Only use the item, don't look at it
                    if useThing:isContainer() then
                        if useThing:getParentContainer() then
                            g_game.open(useThing, useThing:getParentContainer())
                        else
                            g_game.open(useThing)
                        end
                        return true
                    elseif useThing:isMultiUse() then
                        startUseWith(useThing)
                        return true
                    else
                        g_game.use(useThing)
                        return true
                    end
                end

                -- Standard handling for other usable items
                -- For containers (including corpses), only execute quicklooting with Smart Left-Click
                -- Exception: If container has a parent container, open it instead of quicklooting
                if useThing:isContainer() or useThing:isLyingCorpse() then
                    -- Prioritize containers/corpses even if there are creatures on the same tile
                    if useThing:getParentContainer() then
                        -- For containers inside other containers, we want to open them, not quickloot
                        g_game.open(useThing, useThing:getParentContainer())
                        return true
                    elseif useThing:isPickupable() then
                        -- For pickupable containers like quivers, backpacks, etc., open them instead of quicklooting
                        g_game.open(useThing)
                        return true
                    elseif g_game.getFeature(GameThingQuickLoot) and modules.game_quickloot then
                        -- For containers in the world (not inside another container), quickloot
                        g_game.sendQuickLoot(1, useThing)
                        return true
                    end
                elseif useThing:isMultiUse() then
                    startUseWith(useThing)
                    return true
                else
                    local useResult = g_game.use(useThing)

                    if useResult ~= nil then
                        return true
                    end
                end

                -- If we couldn't use the item through any of the above methods,
                -- but it's pickupable, try to pick it up (like in Classic Control mode)
                if useThing:isPickupable() then
                    g_game.move(useThing, useThing:getPosition(), 1)
                    return true
                end

                -- If we couldn't use or pick up the item, try to walk to its position if possible
                local position = useThing:getPosition()
                if position and position.x ~= 0 and autoWalkPos then
                    local player = g_game.getLocalPlayer()
                    player:autoWalk(autoWalkPos)
                    return true
                end

                return true
            end

            -- Only look at things if no usable item was found
            if lookThing and lookThing ~= useThing then
                local lookPosition = lookThing:getPosition()
                local lookTile = nil

                if lookPosition and lookPosition.x ~= 0 then
                    lookTile = g_map.getTile(lookPosition)
                end

                -- For walkable tiles, we want to walk
                if lookTile and lookTile:isWalkable() and autoWalkPos then
                    local player = g_game.getLocalPlayer()
                    player:autoWalk(autoWalkPos)
                    return true
                else
                    -- Only look at the thing if we haven't used it already
                    g_game.look(lookThing)
                    return true
                end
            end

            if autoWalkPos then
                local player = g_game.getLocalPlayer()
                player:autoWalk(autoWalkPos)
                return true
            end
        end

        if keyboardModifiers == KeyboardNoModifier and mouseButton == MouseRightButton then
            createThingMenu(menuPosition, lookThing, useThing, creatureThing)
            return true
        elseif lookThing and keyboardModifiers == KeyboardShiftModifier and
            (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
            g_game.look(lookThing)
            return true
        elseif useThing and useThing:isContainer() and g_keyboard.isPrimaryShiftModifierOnly(keyboardModifiers) and
            (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
            g_game.open(useThing)
            return true
        elseif attackCreature and not attackCreature:isNpc() and g_keyboard.isAltPressed() and
            (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
            g_game.attack(attackCreature)
            return true
        elseif creatureThing and not creatureThing:isNpc() and autoWalkPos and creatureThing:getPosition().z == autoWalkPos.z and g_keyboard.isAltPressed() and
            (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
            g_game.attack(creatureThing)
            return true
        end

        -- classic control
    else
        local lootControlMode = modules.client_options.getOption('lootControlMode')
        local player = g_game.getLocalPlayer()

        -- ###############################
        -- ### MODE 0: LOOT RIGHT CLICK ##
        -- ###############################
        if lootControlMode == 0 then
            -- Right click with no modifiers: main loot functionality
            if mouseButton == MouseRightButton and keyboardModifiers == KeyboardNoModifier then
                -- Handle NPCs first - they should not be attacked
                if creatureThing and creatureThing:isNpc() then
                    local playerPos = player:getPosition()
                    local npcPos = creatureThing:getPosition()
                    if playerPos.z == npcPos.z then
                        local dist = math.max(math.abs(playerPos.x - npcPos.x), math.abs(playerPos.y - npcPos.y))
                        if dist <= 3 then
                            g_game.talk("hi")
                            return true
                        end
                    end
                end
                
                -- Handle creature attacks (match Smart Left-Click behavior)
                if attackCreature and attackCreature ~= player then
                    g_game.attack(attackCreature)
                    return true
                elseif creatureThing and creatureThing ~= player and autoWalkPos and creatureThing:getPosition().z == autoWalkPos.z then
                    g_game.attack(creatureThing)
                    return true
                elseif rightClickWouldWalk(useThing or (lookThing and not lookThing:isCreature() and lookThing:isPickupable() and lookThing)) then
                    return true
                elseif useThing then
                    -- For containers/corpses
                    if useThing:isContainer() or useThing:isLyingCorpse() then
                        -- For containers inside other containers, we want to open them
                        if useThing:getParentContainer() then
                            g_game.open(useThing, useThing:getParentContainer())
                            return true
                        elseif useThing:isPickupable() then
                            -- For pickupable containers like quivers, backpacks, etc., open them instead of quicklooting
                            g_game.open(useThing)
                            return true
                        elseif table.find({ 3497, 3498, 3499, 3500, 3502, 12902 }, useThing:getId()) then
                            -- For depot chests, lockers, depot boxes, inbox, etc., always open them
                            g_game.open(useThing)
                            return true
                        elseif g_game.getFeature(GameThingQuickLoot) and modules.game_quickloot then
                            -- For containers in the world, quickloot
                            g_game.sendQuickLoot(1, useThing)
                            return true
                        else
                            g_game.open(useThing)
                            return true
                        end
                    elseif useThing:isMultiUse() then
                        startUseWith(useThing)
                        return true
                    else
                        g_game.use(useThing)
                        return true
                    end
                end

                -- Handle pickupable items if no container/corpse was handled
                if lookThing and not lookThing:isCreature() and lookThing:isPickupable() then
                    g_game.move(lookThing, lookThing:getPosition(), 1)
                    return true
                end

                -- Nothing to talk to, attack, loot, or use: walk to the clicked tile.
                if autoWalkPos and not modules.client_options.getOption('disableRightClickWalk') then
                    player:autoWalk(autoWalkPos)
                    if g_game.isAttacking() and g_game.getChaseMode() == ChaseOpponent then
                        g_game.setChaseMode(DontChase)
                    end
                    return true
                end
            end

            -- SHIFT+Right click: opens containers without quicklooting
            if mouseButton == MouseRightButton and keyboardModifiers == KeyboardShiftModifier then
                if useThing then
                    if useThing:isContainer() or useThing:isLyingCorpse() then
                        if useThing:getParentContainer() then
                            g_game.open(useThing, useThing:getParentContainer())
                        else
                            g_game.open(useThing)
                        end
                        return true
                    elseif useThing:isMultiUse() then
                        startUseWith(useThing)
                        return true
                    else
                        g_game.use(useThing)
                        return true
                    end
                end
            end

            -- #################################
            -- ### MODE 1: LOOT SHIFT+RIGHT  ###
            -- #################################
        elseif lootControlMode == 1 then
            -- Right click with no modifiers: use or open containers
            if mouseButton == MouseRightButton and keyboardModifiers == KeyboardNoModifier then
                -- Handle NPCs first - they should not be attacked
                if creatureThing and creatureThing:isNpc() then
                    local playerPos = player:getPosition()
                    local npcPos = creatureThing:getPosition()
                    if playerPos.z == npcPos.z then
                        local dist = math.max(math.abs(playerPos.x - npcPos.x), math.abs(playerPos.y - npcPos.y))
                        if dist <= 3 then
                            g_game.talk("hi")
                            return true
                        end
                    end
                end
                
                -- Handle creature attacks
                if attackCreature and attackCreature ~= player then
                    g_game.attack(attackCreature)
                    return true
                elseif creatureThing and creatureThing ~= player and autoWalkPos and creatureThing:getPosition().z == autoWalkPos.z then
                    g_game.attack(creatureThing)
                    return true
                elseif rightClickWouldWalk(useThing) then
                    return true
                elseif useThing then
                    -- For containers
                    if useThing:isContainer() or useThing:isLyingCorpse() then
                        if useThing:getParentContainer() then
                            g_game.open(useThing, useThing:getParentContainer())
                        else
                            g_game.open(useThing)
                        end
                        return true
                    elseif useThing:isMultiUse() then
                        startUseWith(useThing)
                        return true
                    else
                        g_game.use(useThing)
                        return true
                    end
                end

                -- Nothing to talk to, attack, or use: walk to the clicked tile.
                if autoWalkPos and not modules.client_options.getOption('disableRightClickWalk') then
                    player:autoWalk(autoWalkPos)
                    if g_game.isAttacking() and g_game.getChaseMode() == ChaseOpponent then
                        g_game.setChaseMode(DontChase)
                    end
                    return true
                end
            end

            -- SHIFT+Right click: quickloot on containers
            if mouseButton == MouseRightButton and keyboardModifiers == KeyboardShiftModifier then
                if useThing and (useThing:isContainer() or useThing:isLyingCorpse()) then
                    if g_game.getFeature(GameThingQuickLoot) and modules.game_quickloot then
                        g_game.sendQuickLoot(1, useThing)
                        return true
                    end
                end

                -- Handle pickupable items
                if lookThing and not lookThing:isCreature() and lookThing:isPickupable() then
                    g_game.move(lookThing, lookThing:getPosition(), 1)
                    return true
                end
            end

            -- #############################
            -- ### MODE 2: LOOT LEFT     ###
            -- #############################
        elseif lootControlMode == 2 then
            -- Left click with no modifiers: ONLY for loot functionality
            if mouseButton == MouseLeftButton and keyboardModifiers == KeyboardNoModifier then
                -- ONLY for quicklooting and picking up items, NOT for attacking
                if useThing then
                    -- ONLY quickloot containers/corpses in the game world
                    if (useThing:isContainer() or useThing:isLyingCorpse()) and not useThing:getParentContainer() then
                        -- Only handle containers that are in the game world (not in inventory)
                        if table.find({ 3497, 3498, 3499, 3500, 3502, 12902 }, useThing:getId()) then
                            -- For depot chests, lockers, depot boxes, inbox, etc., always open them
                            g_game.open(useThing)
                            return true
                        elseif g_game.getFeature(GameThingQuickLoot) and modules.game_quickloot then
                            g_game.sendQuickLoot(1, useThing)
                            return true
                        else
                            g_game.open(useThing)
                            return true
                        end
                    end
                end

                -- Handle pickupable items in the game world
                if lookThing and not lookThing:isCreature() and lookThing:isPickupable() then
                    g_game.move(lookThing, lookThing:getPosition(), 1)
                    return true
                end
            end

            -- Right click for Loot: Left mode - use items instead of showing context menu
            if mouseButton == MouseRightButton and keyboardModifiers == KeyboardNoModifier then
                -- Handle NPCs first - they should not be attacked
                if creatureThing and creatureThing:isNpc() then
                    local playerPos = player:getPosition()
                    local npcPos = creatureThing:getPosition()
                    if playerPos.z == npcPos.z then
                        local dist = math.max(math.abs(playerPos.x - npcPos.x), math.abs(playerPos.y - npcPos.y))
                        if dist <= 3 then
                            g_game.talk("hi")
                            return true
                        end
                    end
                end
                
                -- Handle creature attacks
                if attackCreature and attackCreature ~= player then
                    g_game.attack(attackCreature)
                    return true
                elseif creatureThing and creatureThing ~= player and autoWalkPos and creatureThing:getPosition().z == autoWalkPos.z then
                    g_game.attack(creatureThing)
                    return true
                elseif rightClickWouldWalk(useThing) then
                    return true
                    -- Use the item if it's a container in inventory or use other items
                elseif useThing then
                    if useThing:isContainer() or useThing:isLyingCorpse() then
                        if useThing:getParentContainer() then
                            g_game.open(useThing, useThing:getParentContainer())
                            return true
                        else
                            g_game.open(useThing)
                            return true
                        end
                    elseif useThing:isMultiUse() then
                        startUseWith(useThing)
                        return true
                    else
                        g_game.use(useThing)
                        return true
                    end
                end

                -- Only show context menu when no usable item is present
                if not useThing then
                    createThingMenu(menuPosition, lookThing, useThing, creatureThing)
                    return true
                end
            end
        end

        -- Common key combinations for all Classic Control modes
        if useThing and useThing:isContainer() and g_keyboard.isPrimaryShiftModifierOnly(keyboardModifiers) and
            (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
            g_game.open(useThing)
            return true
        elseif lookThing and keyboardModifiers == KeyboardShiftModifier and
            (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
            g_game.look(lookThing)
            return true
        elseif lookThing and ((g_mouse.isPressed(MouseLeftButton) and mouseButton == MouseRightButton) or
                (g_mouse.isPressed(MouseRightButton) and mouseButton == MouseLeftButton)) then
            g_game.look(lookThing)
            return true
        elseif attackCreature and not attackCreature:isNpc() and g_keyboard.isAltPressed() and
            (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
            g_game.attack(attackCreature)
            return true
        elseif creatureThing and not creatureThing:isNpc() and autoWalkPos and creatureThing:getPosition().z == autoWalkPos.z and g_keyboard.isAltPressed() and
            (mouseButton == MouseLeftButton or mouseButton == MouseRightButton) then
            g_game.attack(creatureThing)
            return true
        end
    end

    local player = g_game.getLocalPlayer()
    player:stopAutoWalk()

    if autoWalkPos and keyboardModifiers == KeyboardNoModifier and mouseButton == MouseLeftButton then
        -- In Classic Control with Loot: Left option, we want to avoid walking when trying to loot
        local classicControl = modules.client_options.getOption('classicControl')
        local lootControlMode = modules.client_options.getOption('lootControlMode')

        if classicControl and lootControlMode == 2 then
            -- Check if there's a corpse or item we should be looting instead of walking
            -- If not, proceed with autowalk
            local isCorpseOrContainer = useThing and (useThing:isContainer() or useThing:isLyingCorpse())

            if not isCorpseOrContainer and
                not (lookThing and not lookThing:isCreature() and lookThing:isPickupable()) then
                player:autoWalk(autoWalkPos)
                if g_game.isAttacking() and g_game.getChaseMode() == ChaseOpponent then
                    g_game.setChaseMode(DontChase)
                end
            end
        else
            player:autoWalk(autoWalkPos)
            if g_game.isAttacking() and g_game.getChaseMode() == ChaseOpponent then
                g_game.setChaseMode(DontChase)
            end
        end
        return true
    end

    return false
end

local function handleItemInteraction(item, widget, callback)
    local count = item:getCount()
    widget.hotkeyBlock = modules.game_hotkeys.createHotkeyBlock("stackable_item_dialog")
    local itembox = widget:getChildById('item')
    local scrollbar = widget:getChildById('countScrollBar')
    itembox:setItemId(item:getId())
    itembox:setItemCount(count)
    scrollbar:setMaximum(count)
    scrollbar:setMinimum(1)
    scrollbar:setValue(count)

    local spinbox = widget:getChildById('spinBox')
    spinbox:setMaximum(count)
    spinbox:setMinimum(0)
    spinbox:setValue(0)
    spinbox:hideButtons()
    spinbox:focus()
    spinbox.firstEdit = true

    local spinBoxValueChange = function(self, value)
        spinbox.firstEdit = false
        scrollbar:setValue(value)
    end
    spinbox.onValueChange = spinBoxValueChange

    local check = function()
        if spinbox.firstEdit then
            spinbox:setValue(spinbox:getMaximum())
            spinbox.firstEdit = false
        end
    end
    g_keyboard.bindKeyPress('Up', function()
        check()
        spinbox:upSpin()
    end, spinbox)
    g_keyboard.bindKeyPress('Down', function()
        check()
        spinbox:downSpin()
    end, spinbox)
    g_keyboard.bindKeyPress('Right', function()
        check()
        spinbox:upSpin()
    end, spinbox)
    g_keyboard.bindKeyPress('Left', function()
        check()
        spinbox:downSpin()
    end, spinbox)
    g_keyboard.bindKeyPress('PageUp', function()
        check()
        spinbox:setValue(spinbox:getValue() + 10)
    end, spinbox)
    g_keyboard.bindKeyPress('PageDown', function()
        check()
        spinbox:setValue(spinbox:getValue() - 10)
    end, spinbox)

    scrollbar.onValueChange = function(self, value)
        itembox:setItemCount(value)
        spinbox.onValueChange = nil
        spinbox:setValue(value)
        spinbox.onValueChange = spinBoxValueChange
    end

    -- Destroying the focused dialog makes the root focus its topmost visible
    -- focusable child (UIWidget::removeChild -> focusPreviousChild), not
    -- necessarily this panel, and onRootChildFocusChange leaves focus wherever
    -- that lands if the widget looks like it takes keys (a floating miniwindow,
    -- anything holding a text field). The walk keys live on gameRootPanel, so
    -- the player could not walk until clicking the map. Queued after that
    -- handler's own deferred check, so this runs last.
    local returnFocusToGame = function()
        addEvent(function()
            if g_game.isOnline() and gameRootPanel and gameRootPanel:isVisible() then
                gameRootPanel:focus()
            end
        end)
    end

    local okButton = widget:getChildById('buttonOk')
    local moveFunc = function()
        callback(itembox:getItemCount())
        okButton:getParent():destroy()
        widget = nil
        returnFocusToGame()
    end
    local cancelButton = widget:getChildById('buttonCancel')
    local cancelFunc = function()
        cancelButton:getParent():destroy()
        countWindow = nil
        widget = nil
        returnFocusToGame()
    end

    widget.onEnter = moveFunc
    widget.onEscape = cancelFunc

    okButton.onClick = moveFunc
    cancelButton.onClick = cancelFunc
end

function stashItem(item)
    local count = item:getCount()
    if count == 1 then
        g_game.stashStowItem(item:getPosition(), item:getId(), count,
            item:getStackPos(), 0)
        return
    end
    if countWindow then
        if countWindow:isDestroyed() then
            countWindow = nil
        else
            return
        end
    end
    countWindow = g_ui.createWidget('CountStashWindow', rootWidget)

    handleItemInteraction(item, countWindow, function(amount)
        g_game.stashStowItem(item:getPosition(), item:getId(), amount,
            item:getStackPos(), 0)
        countWindow = nil
    end)
end

function moveStackableItem(item, toPos)
    if countWindow then
        if countWindow:isDestroyed() then
            countWindow = nil
        else
            return
        end
    end
    if g_keyboard.isShiftPressed() then
        g_game.move(item, toPos, 1)
        return
    elseif g_keyboard.isCtrlPressed() ~= modules.client_options.getOption('moveStack') then
        g_game.move(item, toPos, item:getCount())
        return
    end

    countWindow = g_ui.createWidget('CountWindow', rootWidget)
    handleItemInteraction(item, countWindow, function(count)
        g_game.move(item, toPos, count)
        countWindow = nil
    end)
end

function onSelectPanel(self, checked)
    if checked then
        for k, v in pairs(panelsList) do
            if v.checkbox == self then
                gameSelectedPanel = v.panel
                break
            end
        end
    end
end

function getRootPanel()
    return gameRootPanel
end

function getMapPanel()
    return gameMapPanel
end

function getRightPanel()
    return gameRightPanel
end

function getMainRightPanel()
    if not gameMainRightPanel then
        gameMainRightPanel = gameRightPanel
    end
    return gameMainRightPanel
end

function getLeftPanel()
    return gameLeftPanel
end

function getRightExtraPanel()
    return gameRightExtraPanel
end

function getLeftExtraPanel()
    return gameLeftExtraPanel
end

function getSelectedPanel()
    return gameSelectedPanel
end

function getBottomPanel()
    return gameBottomPanel
end

function getShowTopMenuButton()
    return showTopMenuButton
end

function getGameTopStatsBar()
    return gameTopPanel
end

function getGameBottomStatsBar()
    return gameBottomStatsBarPanel
end

function getGameMapPanel()
    return gameMapPanel
end

function getBottomActionPanel()
    return gameBottomActionPanel
end

function getLeftActionPanel()
    return gameLeftActionPanel
end

function getRightActionPanel()
    return gameRightActionPanel
end

function getBottomLockPanel()
    return gameBottomLockPanel
end

function getRightLockPanel()
    return gameRightLockPanel
end

function getLeftLockPanel()
    return gameLeftLockPanel
end

function getBottomSplitter()
    return bottomSplitter
end

-- `exclude` is a column about to close: a window handed back into it would be
-- stranded there, open but drawn nowhere until the next login.
function findContentPanelAvailable(child, minContentHeight, exclude)
    local function usable(panel)
        return panel and panel ~= exclude and panel:isVisible()
    end

    if usable(gameSelectedPanel) and gameSelectedPanel:fits(child, minContentHeight, 0) >= 0 then
        return gameSelectedPanel
    end

    for k, v in pairs(panelsList) do
        if v.panel ~= gameSelectedPanel and usable(v.panel) and v.panel:fits(child, minContentHeight, 0) >= 0 then
            return v.panel
        end
    end

    if usable(gameSelectedPanel) then
        return gameSelectedPanel
    end
    return gameRightPanel ~= exclude and gameRightPanel or nil
end

-- Ctrl+. switches between Classic and Classic + Gamewindow. Oak is always full screen, so
-- there it does nothing.
function nextViewMode()
    if not g_settings.getBoolean('classicLook') then
        return
    end
    setViewMode(currentViewMode == VIEW_GAMEWINDOW and VIEW_FULLSCREEN or VIEW_GAMEWINDOW)
end

-- Saves the mode and, in game, shows it.
function setViewMode(mode)
    g_settings.set(VIEW_MODE_SETTING, mode)
    if g_game.isOnline() then
        setupViewMode(mode)
    end
end

-- Full screen until the player picks the gamewindow. Whoever still has 0 or 1 saved (the old
-- Ctrl+. views, the map between the panels) gets the gamewindow in the classic look and full
-- screen in oak.
function savedViewMode()
    if not g_settings.exists(VIEW_MODE_SETTING) or not g_settings.getBoolean('classicLook') then
        return VIEW_FULLSCREEN
    end
    return g_settings.getNumber(VIEW_MODE_SETTING) == VIEW_FULLSCREEN and VIEW_FULLSCREEN or VIEW_GAMEWINDOW
end

-- Holds the extended view at 27x15 -- 13 tiles either side of the player.
--
-- Setting it once during setupViewMode(2) does not stick: updateVisibleDimension
-- (src/client/uimap.cpp:319) recomputes the view on every resize as
--     height = zoom
--     width  = zoom * ratio        (ratio is the pinned 27/15 only while
--                                   limitVisibleRange is true, else the map
--                                   rect's own ratio)
-- so any later pass that changes the zoom or clears the flag silently reshapes
-- the view. setZoom is also clamped to maxZoomOut (uimap.cpp:189), and the
-- startup path can drop that to 11 -- which turns setZoom(15) into 11 without
-- reporting anything.
--
-- Rather than chase which pass does it, this reapplies the whole set whenever
-- the map geometry changes and the dimension has drifted. The equality check
-- makes it a no-op in the normal case, and reasserting guards against
-- re-entering when the setters below trigger another geometry change.
local reassertingView = false

function enforceExtendedView()
    if reassertingView or currentViewMode < VIEW_FULLSCREEN or not gameMapPanel then
        return
    end

    -- 29, not 27. The client is aware of 15 tiles each side (the server sends
    -- 31x18 via sendChangeMapAwareRange), so the data for these exists; 27 was
    -- rendering 13 each side correctly and only 12 were arriving fully on
    -- screen, the outermost column being clipped by the map rect the same way
    -- the top row is. 29 puts a spare column outside the clip on each side so
    -- the 13th lands whole.
    --
    -- Width must stay odd -- MapView::setVisibleDimension rejects even values
    -- outright (src/client/mapview.cpp:695).
    local dimension = gameMapPanel:getVisibleDimension()
    if dimension.width == VIEW_DIMENSION.width and dimension.height == VIEW_DIMENSION.height then
        return
    end

    reassertingView = true
    -- Raised first: setZoom(15) is clamped to this, so a lowered ceiling would
    -- otherwise cap the height and, through it, the width.
    gameMapPanel:setMaxZoomOut(513)
    gameMapPanel:setLimitVisibleRange(true)
    gameMapPanel:setZoom(VIEW_DIMENSION.height)
    gameMapPanel:setVisibleDimension(VIEW_DIMENSION)
    reassertingView = false
end

function setupViewMode(mode)
    if mode == currentViewMode then
        return
    end

    updateSidePanelButtons()

    if currentViewMode == 2 then
        gameMapPanel:addAnchor(AnchorBottom, 'bottomSplitter', AnchorBottom)
        gameMapPanel:addAnchor(AnchorTop, 'gameTopPanel', AnchorBottom)
        gameRootPanel:addAnchor(AnchorTop, 'parent', AnchorTop)
        gameLeftPanel:setOn(modules.client_options.getOption('showLeftPanel'))
        gameRightExtraPanel:setOn(modules.client_options.getOption('showRightExtraPanel'))
        gameLeftExtraPanel:setOn(modules.client_options.getOption('showLeftExtraPanel'))
        gameLeftPanel:setImageColor('white')
        gameRightPanel:setImageColor('white')
        gameRightExtraPanel:setImageColor('white')
        gameLeftExtraPanel:setImageColor('white')
        gameLeftPanel:setMarginTop(0)
        gameRightPanel:setMarginTop(0)
        gameRightExtraPanel:setMarginTop(0)
        gameLeftExtraPanel:setMarginTop(0)
        gameBottomPanel:setImageColor('white')
    end
    if gamewindowActive and mode ~= VIEW_GAMEWINDOW then
        leaveGamewindow()
    end

    if mode == 2 then
        gameMapPanel:fill('parent')
        gameRootPanel:fill('parent')
        gameLeftPanel:setImageColor('alpha')
        gameRightPanel:setImageColor('alpha')
        gameRightExtraPanel:setImageColor('alpha')
        gameLeftExtraPanel:setImageColor('alpha')
        gameLeftPanel:setOn(true)
        gameLeftPanel:setVisible(true)
        gameRightPanel:setOn(true)
        -- Logins usually enter this mode, so the extra columns follow the saved
        -- options here; shutting them left the checkbox ticked over a closed panel.
        gameRightExtraPanel:setOn(modules.client_options.getOption('showRightExtraPanel'))
        gameLeftExtraPanel:setOn(modules.client_options.getOption('showLeftExtraPanel'))
        gameMapPanel:setOn(true)
        gameBottomPanel:setImageColor('#ffffff88')
    elseif mode == VIEW_GAMEWINDOW then
        gameRootPanel:fill('parent')
        gameMapPanel:setOn(true)
    else
        -- Between the outermost open side panels: a closed panel is 0 wide and
        -- the extra panels are chained onto the main ones (gameinterface.otui).
        gameMapPanel:addAnchor(AnchorLeft, 'gameLeftExtraPanel', AnchorRight)
        gameMapPanel:addAnchor(AnchorRight, 'gameRightExtraPanel', AnchorLeft)
    end

    -- After the anchors, never before: setKeepAspectRatio sizes the drawn map
    -- from the widget's rect at that moment. Login switches 2 -> 0 -> 2 in one
    -- frame, and the widget ends where it started, so the engine drops the
    -- deferred geometry event (UIWidget::setRect) that would have resized it --
    -- sized before the anchors, the map stayed drawn in the between-panels box.
    --
    -- Between the side panels the map is letterboxed to keep every tile; the
    -- extended view fills the whole screen instead, so a monitor narrower than
    -- 29:15 crops the outer columns rather than showing bars above and below.
    --
    -- The gamewindow crops the same way: its box has the shape of the full screen.
    if mode >= VIEW_FULLSCREEN then
        gameMapPanel:setLimitVisibleDimension(false)
    end
    gameMapPanel:setKeepAspectRatio(mode < VIEW_FULLSCREEN)
    gameMapPanel:setLimitVisibleRange(mode ~= 0)
    -- The widget recomputes the tile count from the zoom on every zoom change,
    -- so the zoom must stay equal to the view's height.
    gameMapPanel:setZoom(VIEW_DIMENSION.height)
    gameMapPanel:setVisibleDimension(VIEW_DIMENSION)

    applyMobileMargins()
    currentViewMode = mode
    gameMapPanel:setFloorViewMode(0)
    applyExtendedViewLayout(mode == 2)
    if mode == VIEW_GAMEWINDOW then
        enterGamewindow()
    end
    applyActionBarTransparency()
end

-- What the other modules do in both views that have no top bar and no old options panel.
local function setPanelsExtended(extended)
    modules.game_minimap.extendedView(extended)
    modules.game_healthinfo.extendedView(extended)
    modules.game_inventory.extendedView(extended)
    modules.client_topmenu.extendedView(extended)
    modules.game_mainpanel.toggleExtendedViewButtons(extended)
end

-- The gamewindow: the right panel keeps its full height, the other side panels end where the
-- chat begins, and the chat runs under them from the left edge to the right panel.
function enterGamewindow()
    if gamewindowActive then
        return
    end
    gamewindowActive = true
    splitterMarginOutside = bottomSplitter:getMarginBottom()

    for _, button in ipairs({ leftIncreaseSidePanels, leftDecreaseSidePanels,
        rightIncreaseSidePanels, rightDecreaseSidePanels }) do
        button:hide()
    end

    bottomSplitter:setMarginRight(0)
    for _, widget in ipairs({ bottomSplitter, gameBottomStatsBarPanel }) do
        widget:addAnchor(AnchorLeft, 'parent', AnchorLeft)
        widget:addAnchor(AnchorRight, 'gameRightPanel', AnchorLeft)
    end
    gameBottomPanel:addAnchor(AnchorLeft, 'bottomSplitter', AnchorLeft)
    gameBottomPanel:addAnchor(AnchorRight, 'bottomSplitter', AnchorRight)
    for _, panel in ipairs({ gameLeftPanel, gameLeftExtraPanel, gameRightExtraPanel }) do
        panel:addAnchor(AnchorBottom, 'bottomSplitter', AnchorBottom)
    end

    gameWindowFrame:show()
    gameMapPanel:breakAnchors()
    gameMapPanel:addAnchor(AnchorTop, 'gameTopPanel', AnchorBottom)
    gameMapPanel:addAnchor(AnchorHorizontalCenter, 'gameWindowFrame', AnchorHorizontalCenter)
    fitGamewindow()

    addEvent(function()
        if not gamewindowActive then
            return
        end
        modules.game_console.setExtendedView(false)
        setPanelsExtended(true)
        modules.client_topmenu.dockPing()
        modules.game_cooldown.updateDock()
        modules.game_widgets.setIconRow(true)
        fitGamewindow()
    end)
end

-- Back to the anchors of gameinterface.otui; setupViewMode places the map itself.
function leaveGamewindow()
    gamewindowActive = false
    gameWindowFrame:hide()

    bottomSplitter:setMarginRight(1)
    -- The side panels first: they hang on the splitter, and the splitter goes back to hanging on them.
    for _, panel in ipairs({ gameLeftPanel, gameLeftExtraPanel, gameRightExtraPanel }) do
        panel:addAnchor(AnchorBottom, 'parent', AnchorBottom)
    end
    for _, widget in ipairs({ bottomSplitter, gameBottomStatsBarPanel, gameBottomPanel }) do
        widget:addAnchor(AnchorLeft, 'gameLeftExtraPanel', AnchorRight)
        widget:addAnchor(AnchorRight, 'gameRightExtraPanel', AnchorLeft)
    end
    bottomSplitter:setMarginBottom(splitterMarginOutside)
    splitterMarginOutside = nil

    gameMapPanel:breakAnchors()
    gameMapPanel:addAnchor(AnchorTop, 'gameTopPanel', AnchorBottom)
    gameMapPanel:addAnchor(AnchorBottom, 'bottomSplitter', AnchorBottom)
    for _, button in ipairs({ leftIncreaseSidePanels, leftDecreaseSidePanels,
        rightIncreaseSidePanels, rightDecreaseSidePanels }) do
        button:show()
    end

    addEvent(function()
        if gamewindowActive then
            return
        end
        modules.game_widgets.setIconRow(false)
        modules.client_topmenu.dockPing()
        modules.game_cooldown.updateDock()
        -- Full screen sets the same things to true itself (applyExtendedViewLayout).
        if currentViewMode ~= VIEW_FULLSCREEN then
            setPanelsExtended(false)
        end
    end)
end

-- Sizes the map to the room between the side panels, in the shape of the whole screen: the map
-- is cropped by its own shape (MapView::calcFramebufferSource), so the same shape shows the same
-- squares. The chat takes what is left under it.
local fittingGamewindow = false
function fitGamewindow()
    if not gamewindowActive or fittingGamewindow then
        return
    end
    local screen, room = gameRootPanel:getSize(), gameWindowFrame:getWidth()
    local top = gameTopPanel:isVisible() and gameTopPanel:getHeight() or 0
    local bars = math.max(0, gameBottomPanel:getY() - bottomSplitter:getY() - bottomSplitter:getHeight())
    local tallest = screen.height - top - bars - GAMEWINDOW_CHAT_HEIGHT
    if room < 100 or tallest < 100 then
        return
    end

    -- The engine draws the map 1 px inside its widget on every side (UIMap::updateMapSize).
    local shape = (screen.width - 2) / (screen.height - 2)
    local width = room
    local height = math.floor((width - 2) / shape + 2.5)
    if height > tallest then
        height = tallest
        width = math.floor((height - 2) * shape + 2.5)
    end

    fittingGamewindow = true
    gameMapPanel:setSize({ width = width, height = height })
    bottomSplitter:setMarginBottom(screen.height - top - height)
    fittingGamewindow = false
end

function limitZoom()
    limitedZoom = true
end

function updateStatsBar(dimension, placement)
    StatsBar.updateCurrentStats(dimension, placement)
    StatsBar.updateStatsBarOption()
end

function onIncreaseLeftPanels()
    leftDecreaseSidePanels:setEnabled(true)
    if not modules.client_options.getOption('showLeftPanel') then
        modules.client_options.setOption('showLeftPanel', true)
        -- Update action bars when left panel is shown
        if modules.game_actionbar and modules.game_actionbar.updateVisibleWidgetsExternal then
            addEvent(function()
                modules.game_actionbar.updateVisibleWidgetsExternal()
            end)
        end
        return
    end

    if not modules.client_options.getOption('showLeftExtraPanel') then
        modules.client_options.setOption('showLeftExtraPanel', true)
        leftIncreaseSidePanels:setEnabled(false)
        -- Update action bars when left extra panel is shown
        if modules.game_actionbar and modules.game_actionbar.updateVisibleWidgetsExternal then
            addEvent(function()
                modules.game_actionbar.updateVisibleWidgetsExternal()
            end)
        end
        return
    end
end

-- Windows in a closing column move to the others and stay open. One that fits
-- nowhere at full height goes in minimized, so it is still on screen rather than
-- cut off below the column's end.
local function movePanel(mainpanel)
    for _, widget in pairs(mainpanel:getChildren()) do
        local panel = findContentPanelAvailable(widget, widget:getMinimumHeight(), mainpanel)
        if not panel then
            print("Warning: No open column for " .. widget:getId() .. ", leaving it where it is")
        else
            local fits = not widget:isVisible() or panel:fits(widget, widget:getMinimumHeight(), 0) >= 0
            widget:setParent(panel, true)
            if not fits and widget.minimize and not widget:isOn() then
                widget:minimize(true)
            end
        end
    end
end

function onDecreaseLeftPanels()
    leftIncreaseSidePanels:setEnabled(true)
    if modules.client_options.getOption('showLeftExtraPanel') then
        modules.client_options.setOption('showLeftExtraPanel', false)
        movePanel(gameLeftExtraPanel)
        if g_platform.isMobile() then
            leftDecreaseSidePanels:setEnabled(false)
        end
        -- Update action bars when left extra panel is hidden
        if modules.game_actionbar and modules.game_actionbar.updateVisibleWidgetsExternal then
            addEvent(function()
                modules.game_actionbar.updateVisibleWidgetsExternal()
            end)
        end
        return
    end

    if not g_platform.isMobile() then
        if modules.client_options.getOption('showLeftPanel') then
            modules.client_options.setOption('showLeftPanel', false)
            movePanel(gameLeftPanel)
            leftDecreaseSidePanels:setEnabled(false)
            -- Update action bars when left panel is hidden
            if modules.game_actionbar and modules.game_actionbar.updateVisibleWidgetsExternal then
                addEvent(function()
                    modules.game_actionbar.updateVisibleWidgetsExternal()
                end)
            end
            return
        end
    end
end

function onIncreaseRightPanels()
    rightIncreaseSidePanels:setEnabled(false)
    rightDecreaseSidePanels:setEnabled(true)
    modules.client_options.setOption('showRightExtraPanel', true)
    -- Update action bars when right extra panel is shown
    if modules.game_actionbar and modules.game_actionbar.updateVisibleWidgetsExternal then
        addEvent(function()
            modules.game_actionbar.updateVisibleWidgetsExternal()
        end)
    end
end

function onDecreaseRightPanels()
    rightIncreaseSidePanels:setEnabled(true)
    rightDecreaseSidePanels:setEnabled(false)
    movePanel(gameRightExtraPanel)
    modules.client_options.setOption('showRightExtraPanel', false)
    -- Update action bars when right extra panel is hidden
    if modules.game_actionbar and modules.game_actionbar.updateVisibleWidgetsExternal then
        addEvent(function()
            modules.game_actionbar.updateVisibleWidgetsExternal()
        end)
    end
end

function setupOptionsMainButton()
    if logOutMainButton then
        return
    end

    logOutMainButton = modules.game_mainpanel.addSpecialToggleButton('logoutButton', tr('Exit'),
        '/images/options/button_logout',
        tryLogout)
end

function checkAndOpenLeftPanel()
    leftDecreaseSidePanels:setEnabled(true)
    if not modules.client_options.getOption('showLeftPanel') then
        modules.client_options.setOption('showLeftPanel', true)
        return
    end
end

function applyExtendedViewLayout(extendedView)
    if extendedView == isExtendedViewActive then return end
    isExtendedViewActive = extendedView

    local buttons = { leftIncreaseSidePanels, rightIncreaseSidePanels,
        rightDecreaseSidePanels, leftDecreaseSidePanels }

    if extendedView then
        for _, btn in ipairs(buttons) do
            btn:hide()
        end

        if not g_platform.isMobile() then
            gameBottomPanel:breakAnchors()
            gameBottomPanel:bindRectToParent()
            gameBottomPanel:setDraggable(false)
        else
            gameBottomPanel:setWidth(g_window.getWidth() - mobileConfig.mobileWidthJoystick -
                mobileConfig.mobileWidthShortcuts)
            gameBottomPanel:setPosition({
                x = mobileConfig.mobileWidthJoystick,
                y = gameBottomPanel:getY()
            })
        end
        gameBottomPanel:getChildById('rightResizeBorder'):setMaximum(gameBottomPanel:getWidth())
        -- bottomResizeBorder is the chat's TOP edge (it anchors to parent.top,
        -- gameinterface.otui:32, while the panel's bottom is pinned to the
        -- screen). Grabbing it drags the chat taller and shorter -- that one
        -- stays, and the system messages above the chat keep following it,
        -- since textmessage.otui anchors them to gameBottomPanel.top.
        gameBottomPanel:getChildById('bottomResizeBorder'):enable()
        -- rightResizeBorder is the chat's RIGHT edge, which drags the chat
        -- narrower and wider. Disabled: the chat keeps its full width.
        gameBottomPanel:getChildById('rightResizeBorder'):disable()
        gameBottomPanel:addAnchor(AnchorBottom, 'parent', AnchorBottom)
        gameLeftActionPanel:setImageSource(nil)
        gameRightActionPanel:setImageSource(nil)
        gameLeftActionPanel:setBorderWidthRight(0)
        gameRightActionPanel:setBorderWidthLeft(0)
    else
        -- Reset to normal view
        gameLeftActionPanel:setImageSource('/images/ui/actionbar/actionbar_background-light')
        gameRightActionPanel:setImageSource('/images/ui/actionbar/actionbar_background-light')
        gameLeftActionPanel:setBorderWidthRight(1)
        gameRightActionPanel:setBorderWidthLeft(1)
        applyActionBarTransparency()
        for _, btn in ipairs(buttons) do
            btn:setMarginTop(0)
            btn:show()
        end

        -- Reset bottom panel
        gameBottomPanel:setDraggable(false)

        -- Set anchors
        if not g_platform.isMobile() then
            gameBottomPanel:breakAnchors()
            gameBottomPanel:addAnchor(AnchorLeft, 'gameLeftExtraPanel', AnchorRight)
            gameBottomPanel:addAnchor(AnchorRight, 'gameRightExtraPanel', AnchorLeft)
            gameBottomPanel:addAnchor(AnchorTop, 'gameBottomStatsBarPanel', AnchorBottom)
            gameBottomPanel:addAnchor(AnchorBottom, 'parent', AnchorBottom)
        end
        gameBottomPanel:getChildById('bottomResizeBorder'):disable()
        gameBottomPanel:getChildById('rightResizeBorder'):disable()
    end

    addEvent(function()
        modules.game_console.setExtendedView(extendedView)
        modules.game_minimap.extendedView(extendedView)
        modules.game_healthinfo.extendedView(extendedView)
        modules.game_inventory.extendedView(extendedView)
        modules.client_topmenu.extendedView(extendedView)
        modules.game_mainpanel.toggleExtendedViewButtons(extendedView)
    end)
end

function toggleInternalFocus()
    for reason, _ in pairs(focusReason) do
        if reason == 'bosscooldown' then
            modules.game_analyser.toggleBossCDFocus(false)
        end
    end
end

function isInternalLocked()
    if not focusReason or table.empty(focusReason) then
        return false
    end
    return true
end

function toggleFocus(value, reason)
    if not reason then
        reason = ''
    end
    if not value then
        getBottomPanel():focus()
        if not reason then
            reason = ''
        end

        focusReason[reason] = nil
    else
        focusReason[reason] = true
    end

    if not value and #focusReason ~= 0 then
        return
    end

    gameRightPanel:setFocusable(value)
    gameLeftPanel:setFocusable(value)
    gameRightExtraPanel:setFocusable(value)
    gameLeftExtraPanel:setFocusable(value)
end
