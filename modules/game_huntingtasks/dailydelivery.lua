-- Kodiak Adams' daily delivery: the window and the daily part of the Task Tracker.
-- Same module as Grizzly's task window (huntingtasks.lua), on the same opcode (98):
-- the server's payload is {action = 'daily', ...} (OTSERV data/daily_delivery/,
-- DailyDelivery.payload) and every button sends {action = 'daily_<what>'}.
--
--   status: 'none' (a list may be taken), 'open', 'done' (finished, the next one
--           after the server save), 'wait' (cancelled, the same)
--   difficulty, items = {{id, name, need, delivered, carried, equipment}},
--   reward = {lines}, costs = {reroll, switch} (0 = free), cost, near, open

local DIFFICULTIES = {'easy', 'medium', 'hard'}
local LABELS = {easy = 'Easy', medium = 'Medium', hard = 'Hard'}
local GREEN = '#6fcf5f'

local dailyWindow = nil
local daily = nil

local function sendDaily(request)
    local proto = g_game.getProtocolGame()
    if proto then
        proto:sendExtendedOpcode(HUNTING_TASKS_OPCODE, json.encode(request))
    end
end

local function costText(cost)
    return cost and cost > 0 and string.format('%d pts', cost) or 'free'
end

-- Task Tracker --------------------------------------------------------------------

-- Called by refreshTracker (huntingtasks.lua) after the hunting rows. Nothing is
-- added for a player the server sent no daily state (Rookgaard).
function fillDailyTracker(panel)
    if not daily then
        return
    end
    g_ui.createWidget('DailyTrackerBar', panel)
    local header = g_ui.createWidget('DailyTrackerHeader', panel)
    if daily.status == 'none' then
        header:setText(tr('Daily delivery'))
        local status = g_ui.createWidget('DailyTrackerStatus', panel)
        status:getChildById('text'):setText(tr('Get one at Kodiak Adams'))
        status:getChildById('text'):setColor('#e2d6bf')
        return
    end
    header:setText(tr('Daily - %s', LABELS[daily.difficulty] or ''))
    if daily.status ~= 'open' then
        local status = g_ui.createWidget('DailyTrackerStatus', panel)
        local text = status:getChildById('text')
        if daily.status == 'done' then
            text:setText(tr('Delivery done'))
            text:setColor(GREEN)
            status:getChildById('tick'):setVisible(true)
        else
            text:setText(tr('Cancelled'))
            text:setColor('#a89a84')
        end
        status:setTooltip(tr('New task after server save'))
        return
    end
    local row = g_ui.createWidget('DailyTrackerItems', panel)
    for _, entry in ipairs(daily.items or {}) do
        local cell = g_ui.createWidget('DailyTrackerItem', row)
        local item = cell:getChildById('item')
        item:setItemId(entry.id)
        local done = entry.delivered >= entry.need
        if done then
            item:setOpacity(0.45)
        end
        cell:getChildById('tick'):setVisible(done)
        local have = done and entry.need or math.min(entry.carried + entry.delivered, entry.need)
        local count = cell:getChildById('count')
        count:setText(string.format('%d/%d', have, entry.need))
        count:setColor((done or have >= entry.need) and GREEN or '#e2d6bf')
        cell:setTooltip(entry.name)
    end
end

-- The window ------------------------------------------------------------------------

local function refreshDaily()
    if not dailyWindow or not daily then
        return
    end
    local open = daily.status == 'open'
    local costs = daily.costs or {}

    for _, difficulty in ipairs(DIFFICULTIES) do
        local button = dailyWindow:getChildById('diff_' .. difficulty)
        local label = dailyWindow:getChildById('cost_' .. difficulty)
        local active = open and daily.difficulty == difficulty
        button:setOn(active)
        if open then
            button:setEnabled(true)
            label:setText(active and tr('ACTIVE') or (costs.switch == 0 and tr('FREE SWITCH') or tr('SWITCH: %d PTS', costs.switch or daily.cost or 20)))
            label:setColor(active and GREEN or '#a89a84')
        elseif daily.status == 'none' then
            button:setEnabled(true)
            label:setText(tr('TAKE'))
            label:setColor('#a89a84')
        else
            button:setEnabled(false)
            label:setText('')
        end
    end

    local rows = dailyWindow:getChildById('rows')
    rows:destroyChildren()
    local message = dailyWindow:getChildById('message')
    message:setVisible(not open)
    dailyWindow:getChildById('rewardBox'):setVisible(open)
    dailyWindow:getChildById('warning'):setVisible(open)
    dailyWindow:getChildById('rerollButton'):setVisible(open)
    dailyWindow:getChildById('cancelButton'):setVisible(open)
    dailyWindow:getChildById('deliverButton'):setVisible(open)

    if not open then
        if daily.status == 'none' then
            message:setText(tr('Pick a difficulty to get your delivery list.'))
        elseif daily.status == 'done' then
            message:setText(tr('Delivery done. Your next list is ready after the server save.'))
        else
            message:setText(tr('Your next list is ready after the server save.'))
        end
        return
    end

    local everything = #(daily.items or {}) > 0
    for _, entry in ipairs(daily.items or {}) do
        local row = g_ui.createWidget('DailyItemRow', rows)
        local item = row:getChildById('item')
        item:setItemId(entry.id)
        local name = entry.name or ''
        row:getChildById('name'):setText(name:sub(1, 1):upper() .. name:sub(2))
        local done = entry.delivered >= entry.need
        local enough = not done and entry.carried + entry.delivered >= entry.need
        local sub = row:getChildById('sub')
        if not done and not enough then
            everything = false
        end
        if done then
            item:setOpacity(0.45)
            sub:setText(tr('Delivered'))
            sub:setColor(GREEN)
        elseif enough then
            sub:setText(entry.equipment and tr('You carry one') or tr('You carry enough'))
            sub:setColor(GREEN)
        elseif entry.delivered > 0 then
            sub:setText(tr('Delivered %d, you carry %d', entry.delivered, entry.carried))
        else
            sub:setText(tr('You carry %d', entry.carried))
        end
        row:getChildById('tick'):setVisible(done)
        local count = row:getChildById('count')
        local have = done and entry.need or math.min(entry.carried + entry.delivered, entry.need)
        count:setText(string.format('%d / %d', have, entry.need))
        count:setColor((done or enough) and GREEN or '#e2d6bf')
    end

    dailyWindow:getChildById('rewardBox'):getChildById('value'):setText(table.concat(daily.reward or {}, ', '))
    dailyWindow:getChildById('rerollButton'):setText(costs.reroll == 0 and tr('Reroll (free)') or tr('Reroll (%d pts)', costs.reroll or daily.cost or 20))
    local deliver = dailyWindow:getChildById('deliverButton')
    deliver:setEnabled(daily.near == true)
    deliver:setTooltip(daily.near and '' or tr('Deliver at Kodiak Adams'))
    -- Everything on the list carried (or already handed in): one green "Finish Task"
    -- that hands in the rest and pays out. Otherwise "Deliver" hands in what you have.
    if everything then
        deliver:setText(tr('Finish Task'))
        deliver:setWidth(96)
        deliver:setImageColor('#5fbf5f')
        deliver:setColor('#ffffff')
    else
        deliver:setText(tr('Deliver'))
        deliver:setWidth(76)
        deliver:setImageColor('#ffffff')
        deliver:setColor('#dfdfdf')
    end
end

function onDifficulty(difficulty)
    if not daily then
        return
    end
    local label = difficulty:sub(1, 1):upper() .. difficulty:sub(2)
    if daily.status == 'none' then
        -- Ask before the first list too: one per server save, so a curious click
        -- should not be the day's pick (Mike, 15 Dec 2026).
        local box
        box = displayGeneralBox(tr('Take a delivery list'), tr('Take a %s delivery list?\nYou get one list per server save. Rerolling or switching later costs task points after the first free one.', label), {
            {text = tr('Take it'), callback = function() box:destroy(); sendDaily({action = 'daily_take', difficulty = difficulty}) end},
            {text = tr('Not now'), callback = function() box:destroy() end},
        }, nil, function() box:destroy() end)
    elseif daily.status == 'open' and difficulty ~= daily.difficulty then
        -- Not at once: a curious click on another difficulty used to throw the list
        -- away (Mike, 15 Dec 2026). Ask first, and say what it costs.
        local costs = daily.costs or {}
        local cost = tonumber(costs.switch) or 0
        local text = tr('Switch to a new %s list?\nYour current list is cancelled and delivered items go back to your mailbox. Delivered equipment comes back exactly as it was until the server save, after that as a plain piece.', label)
        if cost > 0 then
            text = text .. '\n' .. tr('This switch costs %d task points.', cost)
        else
            text = text .. '\n' .. tr('This switch is free.')
        end
        local box
        box = displayGeneralBox(tr('Switch difficulty'), text, {
            {text = tr('Switch'), callback = function() box:destroy(); sendDaily({action = 'daily_switch', difficulty = difficulty}) end},
            {text = tr('Keep my list'), callback = function() box:destroy() end},
        }, nil, function() box:destroy() end)
    end
end

function onDailyAction(action)
    sendDaily({action = action})
end

-- From the Task Tracker: the window anywhere, to look at the list.
function openDaily()
    sendDaily({action = 'daily_open'})
end

function showDaily()
    if dailyWindow then
        dailyWindow:show()
        dailyWindow:raise()
        dailyWindow:focus()
    end
end

function hideDaily()
    if dailyWindow then
        dailyWindow:hide()
    end
end

-- huntingtasks.lua's onOpcode hands every {action = 'daily'} payload here.
function onDailyPayload(payload)
    daily = payload
    refreshDaily()
    if payload.open then
        showDaily()
    end
    if refreshTrackerNow then
        refreshTrackerNow()
    end
end

function dailyInit()
    g_ui.importStyle('dailydelivery')
    dailyWindow = g_ui.createWidget('DailyDeliveryWindow', modules.game_interface.getRootPanel())
    dailyWindow:hide()
end

function dailyGameEnd()
    hideDaily()
    daily = nil
end

function dailyTerminate()
    if dailyWindow then
        dailyWindow:destroy()
        dailyWindow = nil
    end
    daily = nil
end
