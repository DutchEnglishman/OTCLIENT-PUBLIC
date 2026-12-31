-- Big fish encounters: the fish on the water and the fight bar. TEST BUILD 3, 29 Dec 2026.
-- The fish are drawn by the client itself (g_bigFish, src/client/fishingcast.cpp): the server
-- sends each glide ('leg'), this passes it on. Needs the dev client built with that C++.
-- The SERVER runs the fight (OTSERV data/fishing/bigfish.lua): this only sends when the player
-- presses and lets go (hold left click = the green zone goes left, let go = right) and draws the
-- state the server sends back, smoothed between updates.
local OPCODE = 113
local BAR_SIZE = 1000

local current = nil
local mapPanel = nil
local swallowRelease = false
local lineOut = false -- this player's own bait or line is in the water

-- The rod is drawn from our own pictures (images/rod_<tier>.png, tier = the rod that is used), so
-- the tones and hand points whirlpool casts need are only filler here.
local NO_TONES = {'#808080', '#808080', '#808080'}
local NO_HANDS = {{x = 16, y = 16}, {x = 16, y = 16}, {x = 16, y = 16}, {x = 16, y = 16}}

local function send(message)
  local protocolGame = g_game.getProtocolGame()
  if protocolGame then
    protocolGame:sendExtendedOpcode(OPCODE, json.encode(message))
  end
end

local function close()
  if not current then
    return
  end
  if current.tick then
    removeEvent(current.tick)
  end
  if current.closing then
    removeEvent(current.closing)
  end
  if current.widget and not current.widget:isDestroyed() then
    current.widget:destroy()
  end
  current = nil
  swallowRelease = false
end

local function trackWidth()
  return current.track:getWidth() - 2
end

-- Close to the fisher, on the side away from the fish, so it never covers the fight.
local function place()
  local dim = mapPanel:getVisibleDimension()
  local tile = mapPanel:getHeight() / math.max(1, dim.height)
  local player = g_game.getLocalPlayer()
  local fishAt = g_bigFish and g_bigFish.getPosition(current.fishId)
  local below = true
  if player and fishAt and fishAt[2] then
    local dy = fishAt[2] - player:getPosition().y
    -- only changes sides when the fish is clearly on the other one
    below = current.below
    if below == nil or math.abs(dy) > 1.2 then
      below = dy <= 0.5
    end
  end
  if below == current.below and current.placedHeight == mapPanel:getHeight() then
    return
  end
  current.below = below
  current.placedHeight = mapPanel:getHeight()
  local half = current.widget:getHeight() / 2
  local shift = tile * 1.3 + half
  current.widget:setMarginTop(math.floor(below and shift or -shift - tile * 0.6))
end

local function draw()
  if not current then
    return
  end
  place()
  local s = current.shown
  local t = current.target
  -- ease toward the newest state the server sent
  -- the green zone answers the click here at once (the same rule the server runs) and is only
  -- nudged toward the server's own position, which decides
  local nowMs = g_clock.millis()
  local dt = math.min(0.1, (nowMs - current.lastDraw) / 1000)
  current.lastDraw = nowMs
  if not current.closing then
    local half = current.zoneWidth / 2
    local want = current.pressed and -current.zoneSpeed or current.zoneSpeed
    local change = current.zoneAccel * dt
    current.zoneVel = current.zoneVel + math.max(-change, math.min(change, want - current.zoneVel))
    s.zone = s.zone + current.zoneVel * dt
    if s.zone < half then
      s.zone, current.zoneVel = half, 0
    elseif s.zone > BAR_SIZE - half then
      s.zone, current.zoneVel = BAR_SIZE - half, 0
    end
    s.zone = s.zone + (t.zone - s.zone) * math.min(1, dt * 5)
  end
  s.fish = s.fish + (t.fish - s.fish) * 0.35
  s.ring = s.ring + (t.ring - s.ring) * 0.25

  local w = trackWidth()
  local zw = math.max(4, math.floor(current.zoneWidth * w / BAR_SIZE))
  current.zone:setWidth(zw)
  current.zone:setMarginLeft(1 + math.floor((s.zone - current.zoneWidth / 2) * w / BAR_SIZE))
  -- a shake warns for a sudden dart
  local shake = t.warn and not current.closing and math.floor(math.sin(nowMs / 14) * 4) or 0
  current.fish:setMarginLeft(1 + math.floor(s.fish * w / BAR_SIZE) - 16 + shake)
  if not current.closing then
    current.track:setBorderColor(t.warn and '#e0a030' or '#5a5a5a')
  end
  current.zone:setBackgroundColor(t.inZone and '#2fbf4acc' or '#2fbf4a66')

  local rw = current.ringTrack:getWidth() - 2
  current.ring:setWidth(math.max(0, math.floor(rw * s.ring)))
  local color = s.ring > 0.66 and '#2fbf4a' or (s.ring > 0.33 and '#e0a030' or '#d03a2a')
  current.ring:setBackgroundColor(color)
end

local function show(data)
  close()
  local widget = g_ui.createWidget('BigFishBar', mapPanel)
  current = {
    id = data.id,
    fishId = data.fishId or 0,
    zoneWidth = data.zoneWidth or 200,
    widget = widget,
    track = widget:getChildById('track'),
    zone = widget:getChildById('zone'),
    fish = widget:getChildById('fish'),
    ringTrack = widget:getChildById('ringTrack'),
    ring = widget:getChildById('ring'),
    shown = {zone = data.zone or 500, fish = data.fish or 500, ring = data.ring or 0.3},
    target = {zone = data.zone or 500, fish = data.fish or 500, ring = data.ring or 0.3, inZone = false},
    pressed = false,
    zoneSpeed = data.zoneSpeed or 520,
    zoneAccel = data.zoneAccel or 5000,
    zoneVel = 0,
    lastDraw = g_clock.millis(),
  }
  widget:getChildById('title'):setText(string.format('%s on the line! Keep it in the green', (data.label or 'big fish'):gsub('^%l', string.upper)))
  if data.icon and data.icon > 0 then
    current.fish:setItemId(data.icon)
  end
  current.tick = cycleEvent(draw, 16)
  draw()
end

local function onState(data)
  if not current or current.id ~= data.id then
    return
  end
  current.target.zone = data.zone
  current.target.fish = data.fish
  current.target.ring = data.ring
  current.target.inZone = data.inZone
  current.target.warn = data.warn
end

local function finish(data)
  if not current or current.id ~= data.id then
    return
  end
  if current.pressed then
    current.pressed = false
  end
  current.target.ring = data.result == 'caught' and 1 or 0
  current.track:setBorderColor(data.result == 'caught' and '#2fbf4a' or '#c83232')
  current.widget:getChildById('title'):setText(data.result == 'caught' and 'Caught!' or 'The line snapped...')
  current.closing = scheduleEvent(close, 1200)
end

local function setPressed(down)
  if not current or current.closing then
    return false
  end
  if current.pressed ~= down then
    current.pressed = down
    send({t = 'input', id = current.id, down = down})
  end
  return true
end

-- Pushed in front of the map's own handlers: during a fight, holding the mouse on the map
-- pushes the zone and does nothing else (no walk, no use).
local function onMapPress(widget, mousePos, button)
  if current and not current.closing and button == MouseLeftButton then
    setPressed(true)
    swallowRelease = true
    return true
  end
end

local function onMapRelease(widget, mousePos, button)
  if current and button == MouseLeftButton then
    setPressed(false)
  end
  if swallowRelease and button == MouseLeftButton then
    swallowRelease = false
    return true
  end
end

-- A walk key stops the fishing (Mike, 31 Dec 2026): the bait comes back, or in the fight the
-- fish gets away.
local function onWalkKey()
  if not lineOut then
    return
  end
  lineOut = false
  send({t = 'cancel'})
  close()
end

local function isLocalPlayer(cid)
  local player = g_game.getLocalPlayer()
  return player ~= nil and player:getId() == cid
end

local function hasFishLayer()
  return g_bigFish ~= nil
end

local function onLeg(data)
  if not hasFishLayer() then
    return
  end
  g_bigFish.setLeg(data.id, data.item, data.z, data.fx, data.fy, data.tx, data.ty, data.ms, data.mode or 0)
end

local function onGone(data)
  if hasFishLayer() then
    g_bigFish.remove(data.id)
  end
end

-- The fisher's line: runs to the hooked fish, the rod reacting to the fight.
local function onHook(data)
  local creature = g_map.getCreatureById(data.cid)
  if not creature or not creature.setFishingCastHook then
    return
  end
  creature:setFishingCastPull(data.pull or 0)
  creature:setFishingCastHook(data.fish or 0)
end

-- A cast at a big fish: the rod in its stand in the colors of the rod that is used, the ball float.
local function onCast(data)
  if isLocalPlayer(data.cid) then
    lineOut = true
  end
  local creature = g_map.getCreatureById(data.cid)
  if not creature or not creature.setFishingCastStand then
    return
  end
  creature:startFishingCast({x = data.x, y = data.y, z = data.z}, NO_TONES, NO_HANDS, NO_HANDS)
  creature:setFishingCastStand(data.tier or 0)
end

local function onPull(data)
  if isLocalPlayer(data.cid) then
    lineOut = false
  end
  local creature = g_map.getCreatureById(data.cid)
  if creature then
    creature:pullFishingCast(tonumber(data.item) or 0)
  end
end

local function onSnap(data)
  if isLocalPlayer(data.cid) then
    lineOut = false
  end
  local creature = g_map.getCreatureById(data.cid)
  if creature and creature.snapFishingCast then
    creature:snapFishingCast()
  end
end

function onExtendedOpcode(protocol, opcode, buffer)
  local ok, data = pcall(json.decode, buffer)
  if not ok or type(data) ~= 'table' then
    return
  end
  if data.t == 'leg' then
    onLeg(data)
  elseif data.t == 'gone' then
    onGone(data)
  elseif data.t == 'hook' then
    onHook(data)
  elseif data.t == 'cast' then
    onCast(data)
  elseif data.t == 'pull' then
    onPull(data)
  elseif data.t == 'snap' then
    onSnap(data)
  elseif data.t == 'start' then
    show(data)
  elseif data.t == 'state' then
    onState(data)
  elseif data.t == 'end' then
    finish(data)
  end
end

local function clearFish()
  lineOut = false
  if hasFishLayer() then
    g_bigFish.clear()
  end
end

function init()
  g_ui.importStyle('bigfish')
  if hasFishLayer() and g_bigFish.setLook then
    for itemId, look in pairs(BigFishLooks) do
      g_bigFish.setLook(itemId, look.path, look.cell, look.length, look.depth)
    end
  else
    g_logger.warning('game_bigfish: this client is older than the big fish pictures (build the dev client).')
  end
  connect(g_game, {onGameEnd = clearFish})
  mapPanel = modules.game_interface.getMapPanel()
  connect(mapPanel, {onMousePress = onMapPress, onMouseRelease = onMapRelease}, true)
  connect(g_game, {onGameEnd = close})
  connect(g_game, {onWalkKey = onWalkKey})
  ProtocolGame.registerExtendedOpcode(OPCODE, onExtendedOpcode)
end

function terminate()
  disconnect(mapPanel, {onMousePress = onMapPress, onMouseRelease = onMapRelease})
  disconnect(g_game, {onGameEnd = close})
  disconnect(g_game, {onGameEnd = clearFish})
  disconnect(g_game, {onWalkKey = onWalkKey})
  clearFish()
  ProtocolGame.unregisterExtendedOpcode(OPCODE, onExtendedOpcode)
  close()
end
