-- Depot search: a magnifier on the depot locker and depot chest windows turns
-- that window into a search of the whole chest, bags inside bags included:
-- a name field over the grid, the matches drawn as slots, a double-click or
-- right-click Take moving one into the backpack. The magnifier again, Escape,
-- or opening another bag in the window brings the chest's own grid back.
--
-- The server does the searching (data/scripts/depot_search/depot_search.lua):
-- this client only knows bags it has opened, and Tibia.dat holds no names.
DEPOT_SEARCH_OPCODE = 107

-- Client ids: the depot chest (server 2594) and the lockers (2589-2592, the
-- four facings), whose windows carry the magnifier.
local SEARCHABLE_CLIENT_IDS = {[3502] = true, [3497] = true, [3498] = true, [3499] = true, [3500] = true}
local TYPING_DELAY = 300
local CELL_STEP = 35
-- Search field, two rows of results and the status line, which is what a
-- window shorter than that is grown to while it searches.
local MIN_PANEL_HEIGHT = 4 + 18 + 3 + 2 + 2 * CELL_STEP + 2 + 14 + 2
-- How far past its own grid a searching window may be dragged: the server
-- answers at most 100 matches, 20 rows.
local EXTRA_ROWS = 20

-- The one window searching now, or nil:
-- {container, window, panel, savedHeight, savedMaximum}
local active
local typingEvent
local query = ''
local idleStatus = ''
-- Tooltip text per result, fetched on first hover and dropped with the list
-- it belongs to, since a Take can change what a path holds.
local tips = {}
local entries = {}
local hoveredKey

local function send(message)
    local protocolGame = g_game.getProtocolGame()
    if protocolGame then
        protocolGame:sendExtendedOpcode(DEPOT_SEARCH_OPCODE, json.encode(message))
    end
end

-- The status line doubles as the hovered slot's location, so the text it
-- falls back to on leaving a slot is kept apart.
local function setStatus(text, hovering)
    if not hovering then
        idleStatus = text
    end
    if active then
        active.panel:getChildById('status'):setText(text)
    end
end

local function tipKey(entry)
    return table.concat(type(entry.path) == 'table' and entry.path or {}, '.') .. ':' ..
        tostring(entry.s) .. ':' .. tostring(entry.c)
end

local function hideTip()
    if hoveredKey then
        hoveredKey = nil
        local tooltip = modules.game_itemtooltip
        if tooltip then
            tooltip.hideSharedTooltip()
        end
    end
end

-- The slot hover's own tooltip, drawn with no slot behind it the way a chat
-- item link is (game_itemtooltip.showSharedTooltip).
local function showTip(key, entry)
    local tooltip = modules.game_itemtooltip
    local payload = tips[key]
    if tooltip and payload and payload ~= '' then
        tooltip.showSharedTooltip(payload, tonumber(entry.i) or 0, tonumber(entry.c) or 1)
    end
end

local function locationOf(entry)
    local bags = tostring(entry.b or '')
    return bags == '' and tr('In the depot chest') or tr('In') .. ': ' .. bags
end

local function onResultHover(entry, hovered)
    local key = tipKey(entry)
    if not hovered then
        if hoveredKey == key then
            hideTip()
            setStatus(idleStatus)
        end
        return
    end

    hoveredKey = key
    setStatus(locationOf(entry), true)
    if tips[key] then
        showTip(key, entry)
    else
        send({a = 'tip', k = key, path = entry.path, s = entry.s, c = entry.c})
    end
end

-- Key events only descend through each parent's focused child, and the side
-- panels are unfocusable (corelib/ui/uiminiwindowcontainer.lua), so focus()
-- on the field never reaches it there. focusChild has no focusable check, so
-- the chain is built by hand, as game_trainer does for its fields.
local function forceFocusChain(widget)
    local child = widget
    local parent = child:getParent()
    while parent do
        parent:focusChild(child, ActiveFocusReason)
        child = parent
        parent = child:getParent()
    end
end

local keyboardEvent

local function stopKeyboardWatch()
    if keyboardEvent then
        removeEvent(keyboardEvent)
        keyboardEvent = nil
    end
end

-- Nothing else takes the chain back (a click on the map focuses nothing), so
-- the field hands the keyboard to the chat line itself.
local function releaseKeyboard()
    stopKeyboardWatch()
    local edit = active and active.panel:getChildById('searchEdit')
    if edit and not edit:isDestroyed() and edit:isFocused() then
        edit:getParent():focusChild(nil, ActiveFocusReason)
    end
    modules.game_console.focusChatInput()
end

-- A click anywhere but the field gives the keyboard back. Polled, because a
-- press some other widget consumes never reaches Lua.
local function watchKeyboard()
    keyboardEvent = nil
    local edit = active and active.panel:getChildById('searchEdit')
    if not edit or edit:isDestroyed() or not edit:isActive() then
        return
    end
    local pressed = g_window.isMouseButtonPressed(MouseLeftButton) or
        g_window.isMouseButtonPressed(MouseRightButton) or
        g_window.isMouseButtonPressed(MouseMidButton)
    if pressed and not edit:containsPoint(g_window.getMousePosition()) then
        releaseKeyboard()
        return
    end
    keyboardEvent = scheduleEvent(watchKeyboard, 50)
end

local function takeKeyboard(edit)
    forceFocusChain(edit)
    stopKeyboardWatch()
    keyboardEvent = scheduleEvent(watchKeyboard, 50)
end

local function cancelTyping()
    if typingEvent then
        removeEvent(typingEvent)
        typingEvent = nil
    end
end

local function search()
    typingEvent = nil
    if not active then
        return
    end
    if #query < 2 then
        active.panel:getChildById('results'):destroyChildren()
        setStatus(tr('Type at least 2 letters.'))
        return
    end
    setStatus(tr('Searching...'))
    send({a = 'find', q = query})
end

local function take(entry)
    send({a = 'take', q = query, path = entry.path, s = entry.s, c = entry.c})
end

local function onWindowMinimize(window)
    if active and active.window == window then
        active.panel:hide()
    end
end

-- UIMiniWindow:maximize shows contentsPanel before it signals this.
local function onWindowMaximize(window)
    if active and active.window == window then
        window:getChildById('contentsPanel'):hide()
        active.panel:show()
    end
end

-- restoreGeometry is false when containers.lua has just set the window up for
-- another container, whose height and resize limits are already right.
local function exitSearch(restoreGeometry)
    local state = active
    if not state then
        return
    end
    if keyboardEvent then
        releaseKeyboard()
    end
    active = nil
    cancelTyping()
    hideTip()
    tips = {}
    entries = {}

    local window = state.window
    if not window or window:isDestroyed() then
        return
    end
    disconnect(window, {onMinimize = onWindowMinimize, onMaximize = onWindowMaximize})
    if not state.panel:isDestroyed() then
        state.panel:destroy()
    end
    local button = window:getChildById('searchButton')
    if button then
        button:setOn(false)
    end
    if not window:isOn() then
        window:getChildById('contentsPanel'):show()
    end

    if restoreGeometry then
        local border = window:getChildById('bottomResizeBorder')
        if border and state.savedMaximum then
            border:setMaximum(state.savedMaximum)
        end
        if state.savedHeight and not window:isOn() then
            window:setHeight(state.savedHeight)
        end
    end
end

local function scrollResults(results, mouseWheel)
    local maximum = math.max(0, results:getChildrenRect().height - results:getPaddingRect().height)
    local offset = results:getVirtualOffset()
    offset.y = offset.y + (mouseWheel == MouseWheelUp and -CELL_STEP or CELL_STEP)
    offset.y = math.max(0, math.min(offset.y, maximum))
    results:setVirtualOffset(offset)
    return true
end

local function enterSearch(container)
    exitSearch(true)
    local window = container.window
    if not window or window:isDestroyed() then
        return
    end
    if window:isOn() then
        window:maximize()
    end

    local contents = window:getChildById('contentsPanel')
    local panel = g_ui.createWidget('DepotSearchPanel', window)
    panel:addAnchor(AnchorTop, 'contentsPanel', AnchorTop)
    panel:addAnchor(AnchorLeft, 'contentsPanel', AnchorLeft)
    panel:addAnchor(AnchorRight, 'contentsPanel', AnchorRight)
    panel:addAnchor(AnchorBottom, 'contentsPanel', AnchorBottom)
    -- Swallowed here, so a press in the search area neither falls through to
    -- the container window's own press handler nor starts dragging it.
    panel.onMousePress = function() return true end

    active = {container = container, window = window, panel = panel}

    -- A locker's grid is a single row, too short to show any results in, and
    -- containers.lua caps the drag at the grid's own height.
    local border = window:getChildById('bottomResizeBorder')
    local short = MIN_PANEL_HEIGHT - contents:getHeight()
    if border then
        active.savedMaximum = border:getMaximum()
        border:setMaximum(math.max(active.savedMaximum or 0, window:getHeight() + math.max(short, 0)) +
            EXTRA_ROWS * CELL_STEP)
    end
    if short > 0 then
        active.savedHeight = window:getHeight()
        window:setHeight(window:getHeight() + short)
    end

    contents:hide()
    connect(window, {onMinimize = onWindowMinimize, onMaximize = onWindowMaximize})
    local button = window:getChildById('searchButton')
    if button then
        button:setOn(true)
    end

    local results = panel:getChildById('results')
    results.onMouseWheel = scrollResults

    local edit = panel:getChildById('searchEdit')
    edit.onTextChange = function(self, text)
        query = text:lower()
        cancelTyping()
        typingEvent = scheduleEvent(search, TYPING_DELAY)
    end
    edit.onKeyPress = function(self, keyCode)
        if keyCode == KeyEscape then
            exitSearch(true)
            return true
        elseif keyCode == KeyEnter then
            cancelTyping()
            search()
            releaseKeyboard()
            return true
        end
        return false
    end
    -- false leaves UITextEdit's own cursor placement and selection to run.
    edit.onMousePress = function(self)
        takeKeyboard(self)
        return false
    end
    takeKeyboard(edit)

    query = ''
    setStatus(tr('Type at least 2 letters.'))
end

local function toggle(container)
    if active and active.container == container then
        exitSearch(true)
    else
        enterSearch(container)
    end
end

local function showTakeMenu(entry, mousePos)
    local menu = g_ui.createWidget('PopupMenu')
    menu:setGameMenu(true)
    menu:addOption(tr('Take'), function() take(entry) end)
    menu:display(mousePos)
end

local function showResults(data)
    hideTip()
    tips = {}
    entries = {}
    local results = active.panel:getChildById('results')
    results:destroyChildren()
    results:setVirtualOffset({x = 0, y = 0})

    -- json.decode gives an empty object for an empty Lua table, not a list.
    local list = type(data.results) == 'table' and data.results or {}
    for _, entry in ipairs(list) do
        local slot = g_ui.createWidget('DepotSearchResult', results)
        slot:setItemId(tonumber(entry.i) or 0)
        slot:setItemCount(tonumber(entry.c) or 1)
        entries[tipKey(entry)] = entry

        slot.onMousePress = function() return true end
        slot.onDoubleClick = function()
            take(entry)
            return true
        end
        slot.onMouseRelease = function(self, mousePos, mouseButton)
            if mouseButton == MouseRightButton and self:containsPoint(mousePos) then
                showTakeMenu(entry, mousePos)
                return true
            end
            return false
        end
        connect(slot, {onHoverChange = function(_, hovered) onResultHover(entry, hovered) end})
    end

    local total = tonumber(data.total) or #list
    if data.note then
        -- What a Take did, which outranks the count for this one redraw.
        setStatus(tostring(data.note))
    elseif #query < 2 then
        setStatus(tr('Type at least 2 letters.'))
    elseif total == 0 then
        setStatus(tr('No matches.'))
    elseif total > #list then
        setStatus(string.format('%d found, %d shown.', total, #list))
    else
        setStatus(total == 1 and tr('1 found.') or string.format('%d found.', total))
    end
end

function onExtendedOpcode(protocol, code, buffer)
    if code ~= DEPOT_SEARCH_OPCODE then
        return
    end

    local ok, data = pcall(json.decode, buffer)
    if not ok or type(data) ~= 'table' then
        return
    end

    data = JsonChunks.receive(DEPOT_SEARCH_OPCODE, data, 'results')
    if not data or not active then
        return
    end

    if data.a == 'tip' then
        local key = tostring(data.k)
        if entries[key] then
            tips[key] = tostring(data.payload or '')
            if hoveredKey == key then
                showTip(key, entries[key])
            end
        end
    elseif data.a == 'notice' then
        setStatus(tostring(data.text or ''))
    elseif data.a == 'results' and data.q == query then
        showResults(data)
    end
end

-- The magnifier sits on a locker or chest window only. A container window is
-- reused when a bag inside it is opened, so it is shown or hidden on every
-- open rather than added once, and a search running in it ends.
local function updateHeaderButton(container)
    local containerWindow = container.window
    if not containerWindow or containerWindow:isDestroyed() then
        return
    end

    if active and active.window == containerWindow and active.container ~= container then
        exitSearch(false)
    end

    local item = container:getContainerItem()
    local searchable = item and SEARCHABLE_CLIENT_IDS[item:getId()] or false
    local button = containerWindow:getChildById('searchButton')
    if searchable and not button then
        button = g_ui.createWidget('DepotSearchHeaderButton', containerWindow)
    end
    if button then
        button.onClick = function() toggle(container) end
        button:setVisible(searchable)
        containerWindow:layoutHeaderButtons()
    end
end

-- Deferred: game_containers gives the container its window in its own onOpen,
-- which may run after this one.
local function onContainerOpen(container)
    addEvent(function() updateHeaderButton(container) end)
end

local function onContainerClose(container)
    if active and active.container == container then
        exitSearch(true)
    end
end

local function onGameEnd()
    exitSearch(false)
end

function init()
    g_ui.importStyle('depotsearch')
    connect(Container, {onOpen = onContainerOpen, onClose = onContainerClose})
    connect(g_game, {onGameEnd = onGameEnd})
    ProtocolGame.registerExtendedOpcode(DEPOT_SEARCH_OPCODE, onExtendedOpcode)
end

function terminate()
    exitSearch(true)
    disconnect(Container, {onOpen = onContainerOpen, onClose = onContainerClose})
    disconnect(g_game, {onGameEnd = onGameEnd})
    ProtocolGame.unregisterExtendedOpcode(DEPOT_SEARCH_OPCODE)
end
