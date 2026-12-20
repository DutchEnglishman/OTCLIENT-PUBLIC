-- Depot search: a magnifier on the depot locker and depot chest windows opens
-- a window that finds items by name anywhere in the chest, bags inside bags
-- included, and takes one out into the backpack.
--
-- The server does the searching (data/scripts/depot_search/depot_search.lua):
-- this client only knows bags it has opened, and Tibia.dat holds no names.
DEPOT_SEARCH_OPCODE = 107

-- Client ids: the depot chest (server 2594) and the lockers (2589-2592, the
-- four facings), whose windows carry the magnifier.
local SEARCHABLE_CLIENT_IDS = {[3502] = true, [3497] = true, [3498] = true, [3499] = true, [3500] = true}
local TYPING_DELAY = 300

local window
local typingEvent
local query = ''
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

local function setStatus(text)
    window:getChildById('status'):setText(text)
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

local function onRowHover(entry, hovered)
    local key = tipKey(entry)
    if not hovered then
        if hoveredKey == key then
            hideTip()
        end
        return
    end

    hoveredKey = key
    if tips[key] then
        showTip(key, entry)
    else
        send({a = 'tip', k = key, path = entry.path, s = entry.s, c = entry.c})
    end
end

function close()
    hideTip()
    if typingEvent then
        removeEvent(typingEvent)
        typingEvent = nil
    end
    if window then
        window:hide()
    end
end

local function search()
    typingEvent = nil
    if #query < 2 then
        window:getChildById('results'):destroyChildren()
        setStatus(tr('Type at least 2 letters.'))
        return
    end
    setStatus(tr('Searching...'))
    send({a = 'find', q = query})
end

function open()
    window:show()
    window:raise()
    window:focus()
    local edit = window:getChildById('searchEdit')
    edit:focus()
    query = edit:getText():lower()
    search()
end

local function take(entry)
    send({a = 'take', q = query, path = entry.path, s = entry.s, c = entry.c})
end

local function showResults(data)
    hideTip()
    tips = {}
    entries = {}
    local panel = window:getChildById('results')
    panel:destroyChildren()

    -- json.decode gives an empty object for an empty Lua table, not a list.
    local results = type(data.results) == 'table' and data.results or {}
    for _, entry in ipairs(results) do
        local row = g_ui.createWidget('DepotSearchRow', panel)
        local sprite = row:getChildById('sprite')
        sprite:setItemId(tonumber(entry.i) or 0)
        sprite:setItemCount(tonumber(entry.c) or 1)

        local name = tostring(entry.n or '')
        row:getChildById('name'):setText(name:sub(1, 1):upper() .. name:sub(2))
        local bags = tostring(entry.b or '')
        row:getChildById('location'):setText(bags == '' and tr('In the depot chest') or tr('In') .. ': ' .. bags)
        row:getChildById('takeButton').onClick = function() take(entry) end
        row.onDoubleClick = function() take(entry) end
        entries[tipKey(entry)] = entry
        row.onHoverChange = function(_, hovered) onRowHover(entry, hovered) end
    end

    local total = tonumber(data.total) or #results
    if data.note then
        -- What a Take did, which outranks the count for this one redraw.
        setStatus(tostring(data.note))
    elseif #query < 2 then
        setStatus(tr('Type at least 2 letters.'))
    elseif total == 0 then
        setStatus(tr('Nothing in your depot matches.'))
    elseif total > #results then
        setStatus(string.format('%d found, showing the first %d.', total, #results))
    else
        setStatus(total == 1 and tr('1 found.') or string.format('%d found.', total))
    end
end

function onExtendedOpcode(protocol, code, buffer)
    if code ~= DEPOT_SEARCH_OPCODE or not window then
        return
    end

    local ok, data = pcall(json.decode, buffer)
    if not ok or type(data) ~= 'table' then
        return
    end

    data = JsonChunks.receive(DEPOT_SEARCH_OPCODE, data, 'results')
    if not data or not window:isVisible() then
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
-- open rather than added once.
local function updateHeaderButton(container)
    local containerWindow = container.window
    if not containerWindow or containerWindow:isDestroyed() then
        return
    end

    local item = container:getContainerItem()
    local searchable = item and SEARCHABLE_CLIENT_IDS[item:getId()] or false
    local button = containerWindow:getChildById('searchButton')
    if searchable and not button then
        button = g_ui.createWidget('DepotSearchHeaderButton', containerWindow)
        button.onClick = open
    end
    if button then
        button:setVisible(searchable)
        containerWindow:layoutHeaderButtons()
    end
end

-- Deferred: game_containers gives the container its window in its own onOpen,
-- which may run after this one.
local function onContainerOpen(container)
    addEvent(function() updateHeaderButton(container) end)
end

function init()
    window = g_ui.displayUI('depotsearch')
    window:hide()

    local edit = window:getChildById('searchEdit')
    edit.onTextChange = function(self, text)
        query = text:lower()
        if typingEvent then
            removeEvent(typingEvent)
        end
        typingEvent = scheduleEvent(search, TYPING_DELAY)
    end
    window.onEscape = close
    window:getChildById('closeButton').onClick = close

    connect(Container, {onOpen = onContainerOpen})
    connect(LocalPlayer, {onPositionChange = close})
    connect(g_game, {onGameEnd = close})
    ProtocolGame.registerExtendedOpcode(DEPOT_SEARCH_OPCODE, onExtendedOpcode)
end

function terminate()
    close()
    disconnect(Container, {onOpen = onContainerOpen})
    disconnect(LocalPlayer, {onPositionChange = close})
    disconnect(g_game, {onGameEnd = close})
    ProtocolGame.unregisterExtendedOpcode(DEPOT_SEARCH_OPCODE)
    if window then
        window:destroy()
        window = nil
    end
end
