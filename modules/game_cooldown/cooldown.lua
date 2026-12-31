-- Spell exhausts above the chat: an Attack and a Healing tile for the two
-- shared lanes, then one tile per spell still cooling down. 8.60 has no
-- cooldown packet, so the server sends each cast's figures over this opcode
-- (Spell::sendCooldowns in OTSERV src/spells.cpp).
local SPELL_COOLDOWNS_OPCODE = 78
local TICK_MS = 50

cooldownWindow = nil
cooldownPanel = nil
weatherPanel = nil

local groups = {}
local spells = {}
local cooldownsVisible = false
local boostsShown = false
local weatherShown = false
local tickEvent = nil

local TIMER_FROM_MS = 3000

local function createTimer(parent, fillTarget)
    local label = g_ui.createWidget('SpellTimerLabel', parent)
    label:fill(fillTarget)
    return label
end

local function showProgress(entry, now)
    entry.rect:setPercent(math.min(100, (now - entry.startedAt) * 100 / entry.duration))
    if entry.duration > TIMER_FROM_MS then
        entry.timer:setText(math.ceil((entry.endsAt - now) / 1000))
    else
        entry.timer:setText('')
    end
end

local function hideProgress(entry)
    entry.rect:setPercent(100)
    entry.timer:setText('')
end

local function tick()
    tickEvent = nil
    local now = g_clock.millis()
    local busy = false

    for _, group in pairs(groups) do
        if group.endsAt then
            if now >= group.endsAt then
                group.endsAt = nil
                hideProgress(group)
                group.icon:setOn(false)
            else
                showProgress(group, now)
                busy = true
            end
        end
    end

    for key, entry in pairs(spells) do
        if now >= entry.endsAt then
            entry.icon:destroy()
            spells[key] = nil
            refreshWeatherSeparator()
            arrangeDock()
        else
            showProgress(entry, now)
            busy = true
        end
    end

    if busy then
        tickEvent = scheduleEvent(tick, TICK_MS)
    end
end

local function ensureTicking()
    if not tickEvent then
        tickEvent = scheduleEvent(tick, TICK_MS)
    end
end

local function startGroup(name, ms)
    local group = groups[name]
    if ms <= 0 then
        return
    end
    local now = g_clock.millis()
    group.startedAt = now
    group.duration = ms
    group.endsAt = now + ms
    showProgress(group, now)
    group.icon:setOn(true)
end

local function initials(name)
    local letters = ''
    for word in name:gmatch('%S+') do
        letters = letters .. word:sub(1, 1):upper()
    end
    return letters:sub(1, 2)
end

local function createSpellIcon(runeClientId, words, name)
    if runeClientId > 0 then
        local icon = g_ui.createWidget('SpellRuneIcon', cooldownPanel)
        icon:setItemId(runeClientId)
        return icon
    end

    local spell, profile = Spells.getSpellByWords(words)
    if not spell then
        profile = Spells.getSpellProfileByName(name)
        spell = profile and SpellInfo[profile][name]
    end
    local settings = spell and SpelllistSettings[profile]
    if settings then
        local icon = g_ui.createWidget('SpellIcon', cooldownPanel)
        icon:setImageSource(settings.iconsForGameCooldown)
        icon:setImageClip(Spells.getImageClipCooldown(spell.clientId, profile))
        return icon
    end

    local icon = g_ui.createWidget('SpellTextIcon', cooldownPanel)
    icon:setText(initials(name))
    return icon
end

local function startSpell(ms, runeClientId, words, name)
    if ms <= 0 or name == '' then
        return
    end

    local entry = spells[name]
    if not entry then
        local icon = createSpellIcon(runeClientId, words, name)
        local rect = g_ui.createWidget('SpellProgressRect', icon)
        rect:fill('parent')
        entry = {icon = icon, rect = rect, timer = createTimer(icon, 'parent')}
        spells[name] = entry
        refreshWeatherSeparator()
        arrangeDock()
    end

    local now = g_clock.millis()
    entry.startedAt = now
    entry.duration = ms
    entry.endsAt = now + ms
    showProgress(entry, now)
    entry.icon:setTooltip(string.format('%s (%.1f sec. cooldown)', name, ms / 1000))
end

local function onSpellCooldowns(protocol, opcode, buffer)
    local attack, heal, own, rune, words, name = buffer:match('^(%d+)|(%d+)|(%d+)|(%d+)|([^|]*)|(.*)$')
    if not attack then
        return
    end

    startGroup('attack', tonumber(attack))
    startGroup('healing', tonumber(heal))
    startSpell(tonumber(own), tonumber(rune), words, name)
    ensureTicking()
    signalcall(g_game.onSpellCooldown)
end

local function clear()
    removeEvent(tickEvent)
    tickEvent = nil
    for _, group in pairs(groups) do
        group.endsAt = nil
        hideProgress(group)
        group.icon:setOn(false)
    end
    for _, entry in pairs(spells) do
        entry.icon:destroy()
    end
    spells = {}
    refreshWeatherSeparator()
    arrangeDock()
end

-- "Classic + Gamewindow" (Mike, 30 Dec 2026): no strip above the chat. The tiles stand on the
-- stone at the bottom of the left panel, the badges of game_globalboosts in a row above them.
-- With that panel closed they are above the chat, as in the other looks.
local DOCK_ROW = 23
local DOCK_COLUMNS = 5
local docked = false

local function isDockWanted()
    local interface = modules.game_interface
    return interface.currentViewMode == interface.VIEW_GAMEWINDOW and interface.getLeftPanel():isOn()
end

local function placeConsole()
    local console = modules.game_console.consolePanel
    if not console then
        return
    end
    if docked or not g_game.isOnline() then
        console:removeAnchor(AnchorTop)
        console:fill('parent')
    else
        console:addAnchor(AnchorTop, cooldownWindow:getId(), AnchorBottom)
    end
end

-- The two lanes and the spell tiles, five in a row; a sixth starts a row below, so none is
-- ever hidden.
function arrangeDock()
    if not docked then
        return
    end
    local tiles = cooldownPanel:getChildren()
    local rows = math.max(1, math.ceil(#tiles / DOCK_COLUMNS))
    local badges = (boostsShown or weatherShown) and DOCK_ROW or 0
    cooldownWindow:setHeight((cooldownsVisible and rows * DOCK_ROW or 0) + badges + 2)
    cooldownWindow:getChildById('groupIconAttack'):setMarginTop(2 + badges)
    cooldownWindow:getChildById('groupIconHealing'):setMarginTop(2 + badges)
    cooldownPanel:setMarginTop(2 + badges)
    cooldownPanel:setSize({ width = DOCK_COLUMNS * DOCK_ROW, height = rows * DOCK_ROW })
    for index, tile in ipairs(tiles) do
        tile:breakAnchors()
        tile:addAnchor(AnchorTop, 'parent', AnchorTop)
        tile:addAnchor(AnchorLeft, 'parent', AnchorLeft)
        tile:setMarginLeft((index - 1) % DOCK_COLUMNS * DOCK_ROW)
        tile:setMarginTop(math.floor((index - 1) / DOCK_COLUMNS) * DOCK_ROW)
    end
end

-- Called by game_interface when the view or the left panel changes.
function updateDock()
    local wanted = isDockWanted()
    if wanted ~= docked then
        docked = wanted
        -- The tiles of a running cooldown come back with the next cast; the lanes go on.
        for name, entry in pairs(spells) do
            entry.icon:destroy()
            spells[name] = nil
        end
        local interface = modules.game_interface
        local separator = cooldownWindow:getChildById('separator')
        local healing = cooldownWindow:getChildById('groupIconHealing')
        if not docked then
            placeConsole()
        end
        cooldownWindow:setParent(docked and interface.getRootPanel() or interface.getBottomPanel())
        cooldownWindow:breakAnchors()
        cooldownPanel:breakAnchors()
        weatherPanel:breakAnchors()
        if docked then
            cooldownWindow:addAnchor(AnchorLeft, 'gameLeftPanel', AnchorLeft)
            cooldownWindow:addAnchor(AnchorRight, 'gameLeftPanel', AnchorRight)
            cooldownWindow:addAnchor(AnchorBottom, 'gameLeftPanel', AnchorBottom)
            cooldownPanel:setLayout(UIAnchorLayout.create(cooldownPanel))
            cooldownPanel:addAnchor(AnchorTop, 'parent', AnchorTop)
            cooldownPanel:addAnchor(AnchorLeft, 'groupIconHealing', AnchorRight)
            cooldownPanel:setMarginLeft(3)
            cooldownPanel:setMarginBottom(0)
            weatherPanel:addAnchor(AnchorTop, 'parent', AnchorTop)
            weatherPanel:addAnchor(AnchorLeft, 'parent', AnchorLeft)
            weatherPanel:setHeight(20)
        else
            cooldownWindow:addAnchor(AnchorTop, 'parent', AnchorTop)
            cooldownWindow:addAnchor(AnchorLeft, 'parent', AnchorLeft)
            cooldownWindow:addAnchor(AnchorRight, 'parent', AnchorRight)
            cooldownWindow:getChildById('groupIconAttack'):setMarginTop(2)
            healing:setMarginTop(2)
            local layout = UIHorizontalLayout.create(cooldownPanel)
            layout:setFitChildren(true)
            cooldownPanel:setLayout(layout)
            cooldownPanel:addAnchor(AnchorTop, 'parent', AnchorTop)
            cooldownPanel:addAnchor(AnchorBottom, 'parent', AnchorBottom)
            cooldownPanel:addAnchor(AnchorLeft, 'separator', AnchorRight)
            cooldownPanel:setMarginLeft(5)
            cooldownPanel:setMarginTop(2)
            cooldownPanel:setMarginBottom(2)
            weatherPanel:addAnchor(AnchorTop, 'parent', AnchorTop)
            weatherPanel:addAnchor(AnchorBottom, 'parent', AnchorBottom)
            weatherPanel:addAnchor(AnchorLeft, 'weatherSeparator', AnchorRight)
        end
        separator:setVisible(not docked and cooldownsVisible)
        -- Room for one row under the windows in that panel.
        interface.getLeftPanel():setPaddingBottom(docked and DOCK_ROW + 3 or 0)
    end
    refreshWeatherSeparator()
    refreshVisibility()
    placeConsole()
end

local function online()
    updateDock()
end

local function offline()
    clear()
    local console = modules.game_console.consolePanel
    if console then
        console:removeAnchor(AnchorTop)
        console:fill('parent')
    end
end

function init()
    cooldownWindow = g_ui.loadUI('cooldown', modules.game_interface.getBottomPanel())
    cooldownPanel = cooldownWindow:getChildById('cooldownPanel')
    weatherPanel = cooldownWindow:getChildById('weatherPanel')
    groups.attack = {
        icon = cooldownWindow:getChildById('groupIconAttack'),
        rect = cooldownWindow:getChildById('progressRectAttack')
    }
    groups.healing = {
        icon = cooldownWindow:getChildById('groupIconHealing'),
        rect = cooldownWindow:getChildById('progressRectHealing')
    }
    for _, group in pairs(groups) do
        group.timer = createTimer(cooldownWindow, group.icon:getId())
    end

    for _, settings in pairs(SpelllistSettings) do
        g_textures.preload(settings.iconsForGameCooldown)
    end

    setSpellCooldownsVisible(modules.client_options.getOption('showSpellCooldowns'))
    ProtocolGame.registerExtendedOpcode(SPELL_COOLDOWNS_OPCODE, onSpellCooldowns)
    connect(g_game, {
        onGameStart = online,
        onGameEnd = offline
    })

    if g_game.isOnline() then
        online()
    end
end

function terminate()
    disconnect(g_game, {
        onGameStart = online,
        onGameEnd = offline
    })
    ProtocolGame.unregisterExtendedOpcode(SPELL_COOLDOWNS_OPCODE)
    clear()
    cooldownWindow:destroy()
end

-- The strip also carries game_globalboosts' badges -- the shop boosts on its
-- right, the weather after the spell tiles -- so it stays up while either runs,
-- even with the spell cooldowns switched off.
function refreshVisibility()
    local visible = cooldownsVisible or boostsShown or weatherShown
    cooldownWindow:setVisible(visible)
    cooldownWindow:setHeight(visible and 24 or 0)
    arrangeDock()
end

function setSpellCooldownsVisible(visible)
    cooldownsVisible = visible
    for _, id in ipairs({'groupIconAttack', 'progressRectAttack', 'groupIconHealing', 'progressRectHealing', 'separator', 'cooldownPanel'}) do
        cooldownWindow:getChildById(id):setVisible(visible)
    end
    if docked then
        cooldownWindow:getChildById('separator'):setVisible(false)
    end
    refreshWeatherSeparator()
    refreshVisibility()
end

function setBoostsShown(shown)
    boostsShown = shown
    refreshVisibility()
end

function setWeatherShown(shown)
    weatherShown = shown
    refreshWeatherSeparator()
    refreshVisibility()
end

-- The little | between the spell tiles and the weather badges: only while both
-- are there, and taking no room otherwise, so the badges sit right after the
-- Attack/Healing separator when no spell is cooling down.
function refreshWeatherSeparator()
    if not cooldownWindow then
        return
    end
    local separator = cooldownWindow:getChildById('weatherSeparator')
    local shown = not docked and weatherShown and cooldownsVisible and cooldownPanel:getChildCount() > 0
    separator:setVisible(shown)
    separator:setWidth(shown and 2 or 0)
    separator:setMarginLeft(shown and 5 or 0)
    weatherPanel:setMarginLeft(docked and 4 or shown and 5 or 0)
end
