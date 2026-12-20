-- Countdown overlay for items that expire (time ring, life ring, ...).
--
-- UIItem::draw already renders the text and Item already ticks a countdown down
-- from an absolute end stamp. The only thing protocol 860 cannot do is tell the
-- client how much time is left: the stock field is read in
-- ProtocolGame::parseThing behind GameThingClock *and* the 12.x appearance
-- flags hasClockExpire/hasExpire/hasExpireStop, which an 8.60 .dat never sets.
-- Enabling that feature here would risk the parser consuming five bytes that
-- the server never wrote, so the number comes over an extended opcode instead
-- and is applied to the Item objects directly.

ITEM_TIMER_OPCODE = 62

-- Latest snapshot from the server, plus when it landed. Re-applying has to
-- subtract the elapsed time or every re-apply would restart the countdown and
-- the number on screen would sit still.
local snapshot = {}
local snapshotAt = 0
local applyEvent = nil

-- Steady countdown (Mike, 20 Dec 2026). The server sends whole seconds, rounded
-- down, about once a second, at a moment that has nothing to do with when it
-- takes a second off the item. Restarting the item's clock from each message
-- made the number on screen jump back a second now and then (9m34 -> 9m35 ->
-- 9m34), even on a steady 30 ms connection. So each counting entry keeps one end
-- time here, and a new message only moves it when it is more than DRIFT_MS off.
local DRIFT_MS = 1500
local endsAt = {} -- ref -> { at = g_clock.millis() end time, id = client id }

local function clear(item)
    item:setCharges(0)
    item:setDecaying(false)
    item:setDurationTime(0)
end

local function applyTo(item, entry, seconds, decaying, charges)
    if not item then
        return
    end

    -- While an item is dragged, the widget for a slot is rebuilt before the
    -- next snapshot arrives, so a slot-keyed entry can briefly describe an item
    -- that is no longer there. Refuse a mismatched entry rather than flashing
    -- another item's number.
    --
    -- Compared on CLIENT id (Thing::getId, src/client/thing.h:45), never the
    -- server id: this client and the server ship different items.otb files, so
    -- their server ids disagree and comparing those blanked the overlay
    -- entirely. The client id is what the server sends to render the item, so
    -- both sides agree on it. A 0 or missing id means "unknown", so apply.
    if entry and entry.id and entry.id > 0 then
        local clientId = item:getId()
        if clientId and clientId > 0 and clientId ~= entry.id then
            clear(item)
            return
        end
    end

    item:setCharges(charges or 0)

    if not seconds or seconds <= 0 then
        item:setDecaying(false)
        item:setDurationTime(0)
        return
    end

    -- Order matters: setDurationTime only converts to an absolute end time when
    -- the item is already decaying (src/client/item.cpp:444). A ring in a
    -- backpack is not counting down, so it gets the number without the clock.
    item:setDecaying(decaying)
    if not decaying then
        item:setDurationTime(seconds)
        return
    end

    -- Counting down: the Item runs its own clock once set. setDurationTime
    -- restarts that clock from "now", so only call it for a fresh Item (a rebuilt
    -- widget shows 0) or when it is 2 seconds or more off; a 1 second difference
    -- is only rounding and is left alone, so the seconds tick on steadily.
    local shown = item:getDurationTime() or 0
    if shown == 0 or math.abs(shown - seconds) >= 2 then
        item:setDurationTime(seconds)
    end
end

-- Only a decaying item has moved on since the snapshot landed; a static one --
-- and a charge count -- still reads exactly what the server said.
local function currentValue(entry, elapsed, ref)
    if not entry then
        return nil, false, 0
    end
    if not entry.decaying then
        return entry.seconds, false, entry.charges
    end
    local kept = ref and endsAt[ref]
    if kept then
        local left = kept.at - g_clock.millis()
        return math.max(0, math.ceil(left / 1000)), true, entry.charges
    end
    return entry.seconds - elapsed, true, entry.charges
end

local function apply()
    local player = g_game.getLocalPlayer()
    if not player then
        return
    end

    local elapsed = math.floor((g_clock.millis() - snapshotAt) / 1000)

    for slot = InventorySlotFirst, InventorySlotLast do
        local entry = snapshot['i' .. slot]
        applyTo(player:getInventoryItem(slot), entry, currentValue(entry, elapsed, 'i' .. slot))
    end

    for containerId, container in pairs(g_game.getContainers()) do
        for index, item in ipairs(container:getItems()) do
            -- getItems is 1-based in Lua; the server counts slots from 0.
            local ref = 'c' .. containerId .. '.' .. (index - 1)
            local entry = snapshot[ref]
            applyTo(item, entry, currentValue(entry, elapsed, ref))
        end
    end
end

-- Container and inventory widgets are rebuilt around a move, and a rebuilt
-- widget points at a fresh Item with no duration on it. The snapshot can
-- easily arrive BEFORE that rebuild, so applying it on arrival alone leaves
-- the overlay blank until the next cycle.
--
-- addEvent rather than calling apply() straight from the signal: the rebuild
-- is still in progress while these fire, so this runs once the current batch
-- of container/inventory events has finished. The flag collapses a burst of
-- them -- a single move emits several -- into one pass.
local applyQueued = false
local function requestApply()
    if applyQueued then
        return
    end

    applyQueued = true
    addEvent(function()
        applyQueued = false
        apply()
    end)
end

-- "i5=512:1:0:2171;c0.3=0:0:14:2260" -- seconds, decaying, charges, server id.
-- Inventory slot 5 counting down with no charges; container 0 slot 3 holding 14
-- charges and no timer. An empty buffer is a valid snapshot meaning "nothing to
-- show", which clears the overlay once the last such item is gone.
local function onOpcode(protocol, opcode, buffer)
    snapshot = {}
    snapshotAt = g_clock.millis()

    for entry in string.gmatch(buffer, '[^;]+') do
        local ref, seconds, decaying, charges, id =
            string.match(entry, '^([^=]+)=(%d+):([01]):(%d+):(%d+)$')

        -- The trailing id is optional on purpose. It only sharpens the
        -- drag case, so a server still running the older three-field script
        -- has to keep working rather than having every entry silently fail to
        -- parse and the overlay vanish entirely.
        if not ref then
            ref, seconds, decaying, charges = string.match(entry, '^([^=]+)=(%d+):([01]):(%d+)$')
        end

        if ref then
            snapshot[ref] = {
                seconds = tonumber(seconds),
                decaying = decaying == '1',
                charges = tonumber(charges),
                id = tonumber(id)
            }
        end
    end

    -- Keep or move each counting entry's end time. The server rounds down, so
    -- the real time left is somewhere in [seconds, seconds + 1): take the middle.
    local kept = {}
    for ref, entry in pairs(snapshot) do
        if entry.decaying and entry.seconds > 0 then
            local guess = snapshotAt + entry.seconds * 1000 + 500
            local old = endsAt[ref]
            if old and old.id == entry.id and math.abs(old.at - guess) <= DRIFT_MS then
                kept[ref] = old
            else
                kept[ref] = { at = guess, id = entry.id }
            end
        end
    end
    endsAt = kept

    apply()
end

function init()
    ProtocolGame.registerExtendedOpcode(ITEM_TIMER_OPCODE, onOpcode)

    -- Container and inventory widgets are rebuilt on every refresh, and a
    -- rebuilt widget points at a fresh Item with no duration on it. Rather than
    -- hooking each of those paths, re-apply the cached snapshot on a cycle --
    -- it is idempotent thanks to the elapsed-time subtraction above, and it
    -- self-heals whatever the refresh dropped.
    applyEvent = cycleEvent(apply, 1000)

    connect(Container, {
        onOpen = requestApply,
        onSizeChange = requestApply,
        onUpdateItem = requestApply
    })

    connect(g_game, {
        onInventoryChange = requestApply
    })
end

function terminate()
    ProtocolGame.unregisterExtendedOpcode(ITEM_TIMER_OPCODE)

    disconnect(Container, {
        onOpen = requestApply,
        onSizeChange = requestApply,
        onUpdateItem = requestApply
    })

    disconnect(g_game, {
        onInventoryChange = requestApply
    })

    if applyEvent then
        removeEvent(applyEvent)
        applyEvent = nil
    end

    snapshot = {}
    snapshotAt = 0
    endsAt = {}
end
