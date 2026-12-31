-- The Test Supplier's window: search every item players can carry and take it for free.
-- It opens only when the server says so, when the NPC is greeted on the test server
-- (OTSERV data/scripts/test_supplier/test_supplier.lua). The server does the searching
-- and the giving; this only draws it.
local OPCODE = 114
local TYPING_DELAY = 250

local window = nil
local typingEvent = nil
local selected = nil
-- Tooltip text by server id, asked for on the first hover.
local tips = {}
local hovered = nil

local function send(message)
  local protocolGame = g_game.getProtocolGame()
  if protocolGame then
    protocolGame:sendExtendedOpcode(OPCODE, json.encode(message))
  end
end

local function hideTip()
  if hovered then
    hovered = nil
    if modules.game_itemtooltip then
      modules.game_itemtooltip.hideSharedTooltip()
    end
  end
end

local function showTip(entry)
  local payload = tips[entry.s]
  if payload and payload ~= '' and modules.game_itemtooltip then
    modules.game_itemtooltip.showSharedTooltip(payload, entry.i, 1)
  end
end

local function capitalize(text)
  return (text:gsub('^%l', string.upper))
end

local function setStatus(text, color)
  local label = window:getChildById('status')
  label:setText(text)
  label:setColor(color or '#9d9d9d')
end

local function cancelTyping()
  if typingEvent then
    removeEvent(typingEvent)
    typingEvent = nil
  end
end

local function currentKind()
  local option = window:getChildById('kindBox'):getCurrentOption()
  return option and option.data or ''
end

function init()
  connect(g_game, {onGameStart = create, onGameEnd = destroy})
  ProtocolGame.registerExtendedOpcode(OPCODE, onExtendedOpcode)
  if g_game.isOnline() then
    create()
  end
end

function terminate()
  disconnect(g_game, {onGameStart = create, onGameEnd = destroy})
  ProtocolGame.unregisterExtendedOpcode(OPCODE, onExtendedOpcode)
  destroy()
end

function create()
  if window then
    return
  end
  window = g_ui.displayUI('testsupplier')
  window:hide()
  local amount = window:getChildById('amount')
  amount:setMinimum(1)
  amount:setMaximum(100)
  amount:setValue(1)
  window:getChildById('searchInput').onTextChange = function() searchSoon() end
end

function destroy()
  cancelTyping()
  hideTip()
  if window then
    window:destroy()
    window = nil
  end
  selected = nil
  tips = {}
end

function hide()
  if not window then
    return
  end
  cancelTyping()
  hideTip()
  window:hide()
  modules.game_console.focusChatInput()
end

local function show(data)
  local box = window:getChildById('kindBox')
  box.onOptionChange = nil
  box:clearOptions()
  box:addOption(tr('All items'), '')
  for _, kind in ipairs(data.kinds or {}) do
    box:addOption(kind.label, kind.key)
  end
  box.onOptionChange = function() search() end

  window:getChildById('searchInput'):setText('')
  cancelTyping()
  selectEntry(nil)
  window:getChildById('list'):destroyChildren()
  setStatus(tr('%d items. Type a name or pick a kind.', data.count or 0))
  window:show()
  window:raise()
  window:focus()
  window:getChildById('searchInput'):focus()
end

function searchSoon()
  cancelTyping()
  typingEvent = scheduleEvent(search, TYPING_DELAY)
end

function search()
  cancelTyping()
  if not window or not window:isVisible() then
    return
  end
  local query = window:getChildById('searchInput'):getText():trim()
  local kind = currentKind()
  if query == '' and kind == '' then
    window:getChildById('list'):destroyChildren()
    selectEntry(nil)
    setStatus(tr('Type a name or pick a kind.'))
    return
  end
  send({a = 'find', q = query, k = kind})
end

-- Picking another item never lowers the amount below what fits it, only to its most.
function selectEntry(entry)
  selected = entry
  local take = window:getChildById('takeButton')
  take:setEnabled(entry ~= nil)
  local amount = window:getChildById('amount')
  local most = entry and entry.m or 100
  amount:setMaximum(most)
  if amount:getValue() > most then
    amount:setValue(most)
  end
end

function setMost()
  window:getChildById('amount'):setValue(selected and selected.m or 100)
end

function take()
  if not selected then
    return
  end
  send({a = 'take', s = selected.s, c = window:getChildById('amount'):getValue()})
end

local function drawResults(data)
  local list = window:getChildById('list')
  hideTip()
  list:destroyChildren()
  selectEntry(nil)

  local results = data.results or {}
  for _, entry in ipairs(results) do
    local row = g_ui.createWidget('TestSupplierRow', list)
    local item = row:getChildById('item')
    item:setItemId(entry.i)
    row:getChildById('name'):setText(capitalize(entry.n))
    row:getChildById('number'):setText(tostring(entry.s))
    row.onFocusChange = function(widget, focused)
      if focused then
        selectEntry(entry)
      end
    end
    row.onDoubleClick = function()
      selectEntry(entry)
      take()
      return true
    end
    row.onHoverChange = function(widget, isHovered)
      if not isHovered then
        if hovered == entry.s then
          hideTip()
        end
        return
      end
      hovered = entry.s
      if tips[entry.s] then
        showTip(entry)
      else
        widget.entry = entry
        send({a = 'tip', s = entry.s})
      end
    end
  end
  list.entries = results

  local first = list:getFirstChild()
  if first then
    list:focusChild(first, KeyboardFocusReason)
  end

  local total = data.total or #results
  if total == 0 then
    setStatus(tr('Nothing found.'))
  elseif total > #results then
    setStatus(tr('%d found, the first %d are shown. Type more of the name.', total, #results))
  else
    setStatus(tr('%d found.', total))
  end
end

function onExtendedOpcode(protocol, code, buffer)
  local ok, data = pcall(json.decode, buffer)
  if not ok or type(data) ~= 'table' or not window then
    return
  end

  if data.a == 'open' then
    show(data)
  elseif data.a == 'close' then
    if window:isVisible() then
      hide()
    end
  elseif data.a == 'results' then
    data = JsonChunks.receive(OPCODE, data, 'results')
    -- An answer to something typed over since is dropped; the next one is on its way.
    if data and data.q == window:getChildById('searchInput'):getText():trim() and data.k == currentKind() then
      drawResults(data)
    end
  elseif data.a == 'note' then
    setStatus(data.text or '', '#c8c8c8')
  elseif data.a == 'tip' then
    tips[data.s] = data.payload or ''
    if hovered == data.s then
      for _, entry in ipairs(window:getChildById('list').entries or {}) do
        if entry.s == data.s then
          showTip(entry)
          break
        end
      end
    end
  end
end
