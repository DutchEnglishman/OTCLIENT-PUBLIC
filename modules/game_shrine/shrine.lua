-- A world shrine's choice window. The server opens it (using a shrine sends "open"), closes it
-- once the player walks away or someone else claims the shrine, and decides which buttons are
-- live; a disabled button shows the server's reason as its tooltip.
-- OTSERV: data/shrines/shrines_core.lua.
local CODE = 111

local window = nil
local current = nil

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
  current = nil
end

-- Enables the button, or disables it and returns its reason ("Collect: ...") for the line under
-- the buttons; a button is too narrow to carry the reason in its own text.
local function setButton(button, state, label)
  local enabled = state and state.enabled or false
  button:setEnabled(enabled)
  local reason = state and state.reason or ''
  button:setTooltip(not enabled and reason ~= '' and reason or '')
  if enabled or reason == '' then
    return nil
  end
  return label .. ': ' .. reason
end

-- Every child but the close button hangs off the one above it, and the wrapped labels size
-- themselves to their text, so the window is their stack plus the close button below it.
local function fitHeight()
  local height = window:getPaddingTop() + window:getPaddingBottom()
  for _, child in ipairs(window:getChildren()) do
    if child:getId() ~= 'closeButton' then
      height = height + child:getMarginTop() + child:getHeight()
    end
  end
  local close = window:getChildById('closeButton')
  window:setHeight(height + 10 + close:getHeight())
end

local function show(message)
  if not window then
    return
  end
  current = message.id
  window:setText(message.name)
  local name = window:getChildById('tierName')
  name:setText(message.name)
  name:setColor(message.color or '#ffffff')
  window:getChildById('requirement'):setText(message.minLevel and ('Level ' .. message.minLevel .. ' required') or '')
  local lines = {}
  for _, affliction in ipairs(message.afflictions or {}) do
    if affliction.special then
      table.insert(lines, affliction.name .. ': ' .. affliction.text)
    else
      table.insert(lines, affliction.name .. ' ' .. affliction.text)
    end
  end
  if #lines == 0 then
    table.insert(lines, 'None')
  end
  window:getChildById('afflictions'):setText(table.concat(lines, '\n'))
  local reasons = {}
  table.insert(reasons, setButton(window:getChildById('collectButton'), message.collect, 'Collect'))
  table.insert(reasons, setButton(window:getChildById('challengeButton'), message.challenge, 'Challenge'))
  window:getChildById('reasons'):setText(table.concat(reasons, '\n'))
  fitHeight()
  window:show()
  window:raise()
  window:focus()
end

local function onExtendedOpcode(protocol, opcode, buffer)
  local ok, message = pcall(json.decode, buffer)
  if not ok or type(message) ~= 'table' then
    return
  end
  if message.action == 'open' then
    show(message)
  elseif message.action == 'close' then
    hide()
  elseif message.action == 'claimed' then
    hide()
    if message.text and modules.game_textmessage then
      modules.game_textmessage.displayFailureMessage(message.text)
    end
  end
end

function choose(choice)
  if current then
    send({action = choice, id = current})
  end
end

function close()
  send({action = 'close'})
  hide()
end

local function create()
  if window then
    return
  end
  window = g_ui.displayUI('shrine')
  window:hide()
end

local function destroy()
  if window then
    window:destroy()
  end
  window, current = nil, nil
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
