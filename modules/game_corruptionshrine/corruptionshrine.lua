-- The Shrine of Corruption's window. The server opens it (using a shrine sends "state") and
-- closes it once the player walks away; everything it shows comes from the server's state
-- message. OTSERV: data/corruption/corruption_shrine.lua.
local CODE = 110

local window, slot, orb = nil, nil, nil
local slotPos, slotId = nil, nil
local state = nil

local function send(message)
  local protocol = g_game.getProtocolGame()
  if protocol then
    protocol:sendExtendedOpcode(CODE, json.encode(message))
  end
end

local function hide()
  if window then
    window:hide()
  end
  slotPos, slotId = nil, nil
end

local function liveSlotItem()
  if not slotPos then
    return nil
  end
  local container = g_game.getContainers()[slotPos.y - 0x40]
  local item = container and container:getItem(slotPos.z) or nil
  if item and item:getId() == slotId then
    return item
  end
  return nil
end

-- 1000000 -> 1,000,000
local function formatGold(n)
  local s = tostring(n)
  local out = s:reverse():gsub('(%d%d%d)', '%1,'):reverse()
  return (out:gsub('^,', ''))
end

local function render()
  if not window or not state then
    return
  end
  local item = state.item
  local live = item and liveSlotItem() or nil
  slot:setItem(live)
  ItemsDatabase.setCorruptionGlow(slot, live)
  local name = window:getChildById('itemName')
  local warning = window:getChildById('warning')
  local corrupt = window:getChildById('corruptButton')
  local buy = window:getChildById('buyButton')
  if item then
    name:setText(item.corrupted and (item.name .. ' (corrupted)') or item.name)
    warning:setText(item.eligible and state.warning or (item.reason or ''))
  else
    name:setText('Drag an item here')
    warning:setText('')
  end
  corrupt:setEnabled(item ~= nil and item.eligible == true)
  buy:setEnabled(item == nil and (state.money or 0) >= state.price)
  buy:setText(string.format('Create Orb (%s gold)', formatGold(state.price)))
  if (state.orbs or 0) > 0 then
    orb:setItemId(state.orbClientId)
    window:getChildById('orbHint'):setText(string.format('%d orb%s - drag to your backpack', state.orbs, state.orbs == 1 and '' or 's'))
  else
    orb:setItem(nil)
    window:getChildById('orbHint'):setText('')
  end
end

local function onExtendedOpcode(protocol, code, buffer)
  local ok, message = pcall(json.decode, buffer)
  if not ok or type(message) ~= 'table' or not window then
    return
  end
  if message.action == 'state' then
    state = message.data
    if not state.item then
      slotPos, slotId = nil, nil
    end
    render()
    window:show()
    window:raise()
    window:focus()
  elseif message.action == 'close' then
    hide()
  end
end

-- The orb is a picture of an item, not one the client holds, so a drop never moves it: where
-- it was dropped is read off the widgets under the cursor and the server creates it there.
local function onOrbDragLeave(self, droppedWidget, mousePos)
  UIItem.onDragLeave(self, droppedWidget, mousePos)
  for _, child in ipairs(rootWidget:recursiveGetChildrenByPos(mousePos)) do
    local position = child.position or (child:getParent() and child:getParent().slotPosition)
    if position then
      send({action = 'take', position = {x = position.x, y = position.y, z = position.z}})
      return true
    end
  end
  return true
end

local function create()
  if window then
    return
  end
  window = g_ui.displayUI('corruptionshrine')
  window:hide()
  slot = window:getChildById('slot')
  orb = window:getChildById('orb')
  slot.onDrop = function(self, dragged, mousePos)
    local thing = dragged and dragged.currentDragThing
    if not thing or not thing:isItem() then
      return false
    end
    local position = thing:getPosition()
    slotPos, slotId = position, thing:getId()
    send({action = 'slot', position = {x = position.x, y = position.y, z = position.z}})
    return true
  end
  slot.onMouseRelease = function(self, mousePos, button)
    if button == MouseRightButton then
      slotPos, slotId = nil, nil
      send({action = 'clear'})
      return true
    end
    return false
  end
  orb.onDragLeave = onOrbDragLeave
end

local function destroy()
  if window then
    window:destroy()
  end
  window, slot, orb, state = nil, nil, nil, nil
  slotPos, slotId = nil, nil
end

function confirmCorrupt()
  if not state or not state.item then
    return
  end
  local box
  local function answer(yes)
    if box then
      box:ok()
      box = nil
    end
    if yes then
      send({action = 'corrupt'})
    end
  end
  box = displayGeneralBox('Corrupt ' .. state.item.name .. '?', state.warning,
    {{text = 'Corrupt', callback = function() answer(true) end},
     {text = 'Cancel', callback = function() answer(false) end}},
    function() answer(false) end, function() answer(false) end)
end

function buyOrb()
  send({action = 'buy'})
end

function close()
  send({action = 'close'})
  hide()
end

function init()
  connect(g_game, {onGameStart = create, onGameEnd = destroy})
  ProtocolGame.registerExtendedOpcode(CODE, onExtendedOpcode)
  if g_game.isOnline() then
    create()
  end
end

function terminate()
  disconnect(g_game, {onGameStart = create, onGameEnd = destroy})
  ProtocolGame.unregisterExtendedOpcode(CODE, onExtendedOpcode)
  destroy()
end
