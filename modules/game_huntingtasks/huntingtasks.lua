-- Hunting tasks: the task window and the Task Tracker, for two boards that
-- share this module -- Grizzly Adams' (opcode 98, data/hunting_tasks/ on
-- OTSERV) and Bram the Old Trapper's Paw and Fur Society on Rookgaard (opcode
-- 105, data/rook_hunting_tasks/).
--
-- The server owns all state. Every payload is complete, and every button only
-- asks and waits for the next payload, on the opcode of the board shown.
--   {action = 'window', open, level, maxActive, maxRuns, laterRewards, active, tasks}
--   {action = 'tracker', active = {{id, name, kills, required, outfit}, ...}}
-- Bram's adds `npc`, `marks` (spendable hunting marks), `marksTotal` (every
-- mark ever earned), `repeatable` (false: a task done to its last stage is
-- finished for good) and per task `stages` (one reward list per stage, in place
-- of the shared `laterRewards`).

HUNTING_TASKS_OPCODE = 98
ROOK_HUNTING_TASKS_OPCODE = 105
local BOARD_OPCODES = {HUNTING_TASKS_OPCODE, ROOK_HUNTING_TASKS_OPCODE}

local window = nil
local tracker = nil
local trackerButton = nil
local protocol = nil

-- The board whose window is on screen, and its last payload.
local state = nil
local stateOpcode = HUNTING_TASKS_OPCODE
-- Last tracker payload per board, and the board the tracker shows.
local trackers = {}
local trackerOpcode = nil
local currentTab = 'active'
local selectedId = nil
-- nil shows every task; 'monsters' or 'bosses' only that kind (task.boss).
local kindFilter = nil

local SORTS = {'Level', 'Name', 'Kills'}
local COLOR_DONE = '#6fae5c'
local COLOR_CURRENT = '#d39b3a'
local COLOR_EMPTY = '#2a2b2f'

local function send(request)
    if protocol then
        protocol:sendExtendedOpcode(stateOpcode, json.encode(request))
    end
end

-- "Bram the Old Trapper" -> "Bram"; Grizzly's board names no npc.
local function npcShortName(npc)
    return type(npc) == 'string' and npc:match('^%S+') or 'Grizzly'
end

-- A task repeats past its last run when the board does and the task does not
-- say `repeatable = false` (Grizzly's tasks with noRepeat, Dec 2026).
local function taskRepeats(task)
    return state.repeatable == true and task.repeatable ~= false
end

local function canStartAgain(task)
    return task.runs < state.maxRuns or taskRepeats(task)
end

-- One monster of a group task (HuntingTaskCreature in huntingtasks.otui).
local CELL_WIDTH = 98

local function emptyOutfit()
    return {type = 0, head = 0, body = 0, legs = 0, feet = 0, addons = 0}
end

-- Shows a task's creature filling its box (creatureBox, with the UICreature
-- "creature" inside it, huntingtasks.otui). The client paints every creature on a
-- 64x64 canvas made for 2x2 monsters and shrinks that canvas into the widget, so a
-- 1x1 monster (most of them) came out at half size. A 1x1 one gets a widget twice
-- the box, centred on it, so the monster itself fills the box.
local function showCreature(parent, outfit)
    outfit = outfit or emptyOutfit()
    local box = parent:getChildById('creatureBox')
    local widget = box:getChildById('creature')
    widget:setOutfit(outfit)
    local inner = box:getWidth() - 2
    -- The client puts what is really drawn in the middle (Mike, 31 Dec 2026: Sea Serpent,
    -- Bonebeast and Mutated Tiger hung to one side). An older client keeps the way below.
    if widget.setCreatureMiddle then
        widget:setCreatureMiddle(true)
        widget:setWidth(inner)
        widget:setHeight(inner)
        return
    end
    local size = inner
    if outfit.type and outfit.type > 0 then
        local thing = g_things.getThingType(outfit.type, ThingCategoryCreature)
        if thing and thing:getWidth() <= 1 and thing:getHeight() <= 1 then
            size = inner * 2
        end
    end
    widget:setWidth(size)
    widget:setHeight(size)
end

local function activeEntry(id)
    for _, entry in ipairs(state and state.active or {}) do
        if entry.id == id then
            return entry
        end
    end
    return nil
end

local function taskById(id)
    for _, task in ipairs(state and state.tasks or {}) do
        if task.id == id then
            return task
        end
    end
    return nil
end

local function inTab(task, tab)
    if tab == 'active' then
        return activeEntry(task.id) ~= nil
    elseif tab == 'completed' then
        -- Bram's tasks count as completed once every stage is claimed; Grizzly's
        -- from the first run.
        if task.stages and state.repeatable ~= true then
            return task.runs >= state.maxRuns
        end
        return task.runs > 0
    end
    return not activeEntry(task.id) and canStartAgain(task)
end

local function hasBossTasks()
    for _, task in ipairs(state and state.tasks or {}) do
        if task.boss == true then
            return true
        end
    end
    return false
end

local function matches(task, query)
    if kindFilter and (task.boss == true) ~= (kindFilter == 'bosses') then
        return false
    end
    if query == '' or task.name:lower():find(query, 1, true) then
        return true
    end
    for _, monster in ipairs(task.monsters or {}) do
        if monster:find(query, 1, true) then
            return true
        end
    end
    return false
end

local function countIn(tab)
    local n = 0
    for _, task in ipairs(state.tasks) do
        if inTab(task, tab) then
            n = n + 1
        end
    end
    return n
end

local function setPips(row, runs, maxRuns)
    for i = 1, 3 do
        local pip = row:recursiveGetChildById('pip' .. i)
        if i > maxRuns then
            pip:setVisible(false)
        elseif i <= runs then
            pip:setBackgroundColor(COLOR_DONE)
        elseif i == runs + 1 then
            pip:setBackgroundColor(COLOR_CURRENT)
        else
            pip:setBackgroundColor(COLOR_EMPTY)
        end
    end
end

-- 1400 -> "1,400".
local function withCommas(n)
    local s = tostring(n)
    local result = s:reverse():gsub('(%d%d%d)', '%1,'):reverse()
    return (result:gsub('^,', ''))
end

local function fillRun(widget, title, lines, status)
    widget:getChildById('title'):setText(title .. (status == 'done' and '  (done)' or ''))
    widget:getChildById('lines'):setText(#lines > 0 and ('- ' .. table.concat(lines, '\n- ')) or '-')
    widget:setBorderColor(status == 'current' and COLOR_CURRENT or '#0e0f11')
    widget:getChildById('title'):setColor(status == 'current' and COLOR_CURRENT or (status == 'done' and COLOR_DONE or '#8a8e95'))
    widget:setOpacity(status == 'done' and 0.6 or 1)
end

local function refreshDetail()
    local detail = window:getChildById('detail')
    local task = selectedId and taskById(selectedId)
    detail:setVisible(task ~= nil)
    if not task then
        return
    end

    local entry = activeEntry(task.id)
    showCreature(detail, task.outfit)
    detail:getChildById('name'):setText(task.name)
    -- A group task shows every monster as a picture under the runs instead of the
    -- "Counts:" line; a single-monster task keeps the line (Mike, 15 Dec 2026).
    local creatures = detail:getChildById('creatures')
    creatures:destroyChildren()
    local list = task.creatures or {}
    local grid = #list > 1
    detail:getChildById('counts'):setText(grid and tr('Counts the monsters below') or ('Counts: ' .. table.concat(task.monsters or {}, ', ')))
    if grid then
        local nameHeight = 0
        for _, entry in ipairs(list) do
            local cell = g_ui.createWidget('HuntingTaskCreature', creatures)
            showCreature(cell, entry.outfit)
            local name = (entry.name or ''):gsub("(%a)([%w']*)", function(first, rest) return first:upper() .. rest end)
            -- A name wider than its cell goes on two lines (Barbarian / Headsplitter).
            local label = cell:getChildById('name')
            label:setText(name)
            if label:getTextSize().width > CELL_WIDTH then
                local first, rest = name:match('^(%S+)%s+(.+)$')
                if first then
                    label:setText(first .. '\n' .. rest)
                    nameHeight = 12
                end
            end
            cell:setTooltip(name)
        end
        local cellHeight = 62 + nameHeight
        creatures:getLayout():setCellSize({ width = CELL_WIDTH, height = cellHeight })
        -- As many columns as really fit (the grid wraps on its own); counting 4 made the
        -- box too short when only 3 fit, so a third row (Spider, Bug) was cut off.
        local columns = 4
        local width = creatures:getWidth()
        if width > 0 then
            columns = math.max(1, math.floor((width + 2) / (CELL_WIDTH + 2)))
        end
        local rows = math.ceil(#list / columns)
        creatures:setHeight(rows * cellHeight + (rows - 1) * 2)
    else
        creatures:setHeight(0)
    end
    creatures:setVisible(grid)

    local function fact(id, title, value)
        local widget = detail:getChildById(id)
        widget:getChildById('title'):setText(title)
        widget:getChildById('value'):setText(value)
    end
    local repeating = taskRepeats(task) and task.runs >= state.maxRuns
    fact('factKills', tr('Kills'), tostring(task.kills))
    if task.stages then
        -- Bram's tasks carry no recommended level; the slot shows the stage.
        local nextStage = string.format('%d / %d', task.runs + 1, state.maxRuns)
        if repeating then
            nextStage = tr('Repeat')
        elseif task.runs >= state.maxRuns then
            nextStage = tr('None, finished')
        end
        fact('factLevel', tr('Next stage'), nextStage)
    end
    -- Grizzly's tasks show no level box (the level is in the list on the left, Mike
    -- 16 Dec 2026): Kills and Completed share the row. Bram's stage tasks keep it.
    local factKills = detail:getChildById('factKills')
    local factLevel = detail:getChildById('factLevel')
    factLevel:setVisible(task.stages ~= nil)
    if task.stages then
        factLevel:setWidth(136)
        factLevel:setMarginLeft(6)
        factKills:setWidth(136)
    else
        factLevel:setWidth(0)
        factLevel:setMarginLeft(0)
        local width = detail:getPaddingRect().width
        factKills:setWidth(width > 0 and math.floor((width - 6) / 2) or 205)
    end
    local runsText = string.format('%d / %d', math.min(task.runs, state.maxRuns), state.maxRuns)
    if task.runs > state.maxRuns then
        runsText = runsText .. string.format(' + %d', task.runs - state.maxRuns)
    end
    fact('factRuns', tr('Completed'), runsText)

    local progress = detail:getChildById('progress')
    progress:setVisible(entry ~= nil)
    progress:setHeight(entry and 16 or 0)
    progress:setMarginTop(entry and 8 or 0)
    if entry then
        local kills = math.min(entry.kills, task.kills)
        progress:setPercent(math.floor(100 * kills / math.max(task.kills, 1)))
        progress:setText(string.format('%d / %d', kills, task.kills))
    end

    for run = 1, 3 do
        local widget = detail:getChildById('run' .. run)
        widget:setVisible(run <= state.maxRuns)
        if task.stages then
            local lines = task.stages[run] or {}
            local status = run <= task.runs and 'done' or (run == task.runs + 1 and 'current' or nil)
            local title = tr('Stage %d', run)
            if repeating and run == state.maxRuns then
                -- A repeat pays the last stage's hunting marks and nothing else.
                status = 'current'
                title = tr('Stage %d - repeat: marks only', run)
            end
            fillRun(widget, title, lines, status)
        else
            -- A task with its own runs 2 and 3 sends them as `later`.
            local later = type(task.later) == 'table' and task.later or state.laterRewards
            local lines = run == 1 and (task.reward or {}) or (later[run - 1] or {})
            local status = run <= task.runs and 'done' or (run == task.runs + 1 and 'current' or nil)
            local title = tr('Run %d', run)
            if type(task.runKills) == 'table' and task.runKills[run] then
                title = title .. ' - ' .. withCommas(task.runKills[run]) .. ' ' .. tr('kills')
            end
            if repeating and run == state.maxRuns then
                -- Past its last run Grizzly's task repeats for ever, for its own reward.
                status = 'current'
                title = tr('Repeat (done %d)', task.runs - state.maxRuns)
                lines = type(task.repeatReward) == 'table' and task.repeatReward or lines
            end
            fillRun(widget, title, lines, status)
        end
    end

    local startButton = detail:getChildById('startButton')
    local cancelButton = detail:getChildById('cancelButton')
    local claimButton = detail:getChildById('claimButton')
    startButton:setVisible(entry == nil)
    cancelButton:setVisible(entry ~= nil)
    claimButton:setVisible(entry ~= nil)
    startButton:setEnabled(canStartAgain(task) and #state.active < state.maxActive)
    claimButton:setEnabled(entry ~= nil and entry.kills >= task.kills)
end

local function sortTasks(list)
    local sortBy = window:getChildById('sortBox'):getText()
    table.sort(list, function(a, b)
        if sortBy == 'Name' then
            return a.name < b.name
        elseif sortBy == 'Kills' then
            if a.kills ~= b.kills then return a.kills < b.kills end
        elseif a.level ~= b.level then
            return a.level < b.level
        end
        return a.name < b.name
    end)
end

function refreshList()
    if not window or not state then
        return
    end

    local query = window:getChildById('searchEdit'):getText():lower()
    local list = {}
    for _, task in ipairs(state.tasks) do
        if inTab(task, currentTab) and matches(task, query) then
            list[#list + 1] = task
        end
    end
    sortTasks(list)

    local taskList = window:getChildById('taskList')
    taskList:destroyChildren()

    local selectedRow = nil
    for _, task in ipairs(list) do
        local row = g_ui.createWidget('HuntingTaskRow', taskList)
        row.taskId = task.id
        showCreature(row, task.outfit)
        row:getChildById('name'):setText(task.name)
        local entry = activeEntry(task.id)
        local bar = row:getChildById('bar')
        if entry then
            row:getChildById('sub'):setText(string.format('%d / %d', math.min(entry.kills, task.kills), task.kills))
            bar:setPercent(math.floor(100 * math.min(entry.kills, task.kills) / math.max(task.kills, 1)))
        else
            if task.stages then
                row:getChildById('sub'):setText(string.format('%d kills', task.kills))
            else
                row:getChildById('sub'):setText(string.format('Lv %d  -  %d kills', task.level, task.kills))
            end
            bar:setVisible(false)
        end
        setPips(row, task.runs, state.maxRuns)
        if task.id == selectedId then
            selectedRow = row
        end
    end

    -- Keep the selection when it is still in the list, otherwise take the top.
    if not selectedRow then
        selectedRow = taskList:getFirstChild()
    end
    if selectedRow then
        selectedId = selectedRow.taskId
        taskList:focusChild(selectedRow, KeyboardFocusReason)
        taskList:ensureChildVisible(selectedRow)
    else
        selectedId = nil
    end

    local emptyText = ''
    if #list == 0 then
        emptyText = currentTab == 'active' and tr('No active tasks. Pick one under Available.') or tr('No tasks match.')
    end
    window:getChildById('emptyLabel'):setText(emptyText)

    refreshDetail()
end

local function refreshHeader()
    window:getChildById('tab_active'):setText(tr('Active') .. string.format(' %d/%d', #state.active, state.maxActive))
    window:getChildById('tab_available'):setText(tr('Available') .. ' ' .. countIn('available'))
    window:getChildById('tab_completed'):setText(tr('Completed') .. ' ' .. countIn('completed'))
    for _, tab in ipairs({'active', 'available', 'completed'}) do
        window:getChildById('tab_' .. tab):setOn(tab == currentTab)
    end
    local filtering = hasBossTasks()
    if not filtering then
        kindFilter = nil
    end
    for _, kind in ipairs({'monsters', 'bosses'}) do
        local button = window:getChildById('filter_' .. kind)
        button:setVisible(filtering)
        button:setOn(kind == kindFilter)
    end

    local slots = window:recursiveGetChildById('slots')
    slots:destroyChildren()
    for i = 1, state.maxActive do
        local slot = g_ui.createWidget('HuntingTaskSlot', slots)
        if i <= #state.active then
            slot:setBackgroundColor(COLOR_CURRENT)
        end
    end
    -- Bram's board shows marks in place of the level: earned (never lowered by
    -- spending, the quest log's total) and current (what the shop can spend).
    local levelLabel = window:recursiveGetChildById('levelLabel')
    local marksLabel = window:recursiveGetChildById('marksLabel')
    marksLabel:setVisible(state.marks ~= nil)
    if state.marks ~= nil then
        levelLabel:setText(tr('Gained hunting marks: %d', tonumber(state.marksTotal) or 0))
        marksLabel:setText(tr('Current hunting marks: %d', tonumber(state.marks) or 0))
    else
        levelLabel:setText(tr('Your level: %d', state.level))
    end
end

function selectTab(tab)
    currentTab = tab
    selectedId = nil
    if state then
        refreshHeader()
        refreshList()
    end
end

function toggleKind(kind)
    kindFilter = kindFilter ~= kind and kind or nil
    selectedId = nil
    if state then
        refreshHeader()
        refreshList()
    end
end

function onAction(action)
    if selectedId then
        send({action = action, id = selectedId})
    end
end

function show()
    if window then
        window:show()
        window:raise()
        window:focus()
    end
end

function hide()
    if window then
        window:hide()
    end
end

-- Task Tracker --------------------------------------------------------------

-- The last tracker figures, so Kodiak's daily part (dailydelivery.lua) can redraw
-- the tracker without a new hunting payload.
local lastTracker = {}

local function refreshTracker(active, maxActive, npc)
    if not tracker then
        return
    end
    lastTracker = {active = active, maxActive = maxActive, npc = npc}
    local panel = tracker:getChildById('contentsPanel')
    panel:destroyChildren()
    local rowCount = 0
    -- A thin line between the slots (Dec 2026).
    local function line()
        if rowCount > 0 then
            g_ui.createWidget('HuntingTrackerLine', panel)
        end
        rowCount = rowCount + 1
    end
    for _, entry in ipairs(active or {}) do
        line()
        local row = g_ui.createWidget('HuntingTrackerRow', panel)
        local kills = math.min(entry.kills, entry.required)
        local done = kills >= entry.required
        showCreature(row, entry.outfit)
        row:getChildById('name'):setText(entry.name)
        row:getChildById('name'):setColor('#eef2f6')
        local bar = row:getChildById('bar')
        bar:setPercent(math.floor(100 * kills / math.max(entry.required, 1)))
        -- A finished task just shows its full count on a green bar, no text (Mike, 18 Dec).
        bar:setText(string.format('%d / %d', kills, entry.required))
        bar:setBackgroundColor(done and COLOR_DONE or COLOR_CURRENT)
    end
    for _ = #(active or {}) + 1, maxActive or 5 do
        line()
        g_ui.createWidget('HuntingTrackerEmpty', panel)
    end
    -- Kodiak Adams' daily delivery, under the hunting slots.
    if fillDailyTracker then
        fillDailyTracker(panel)
    end
end

function refreshTrackerNow()
    refreshTracker(lastTracker.active, lastTracker.maxActive, lastTracker.npc)
end

function toggleTracker()
    if not tracker then
        return
    end
    if tracker:isVisible() then
        tracker:close()
    else
        if not tracker:getParent() then
            local panel = modules.game_interface.findContentPanelAvailable(tracker, tracker:getMinimumHeight())
            if not panel then
                return
            end
            panel:addChild(tracker)
        end
        tracker:open()
    end
end

function onTrackerOpen()
    if trackerButton then
        trackerButton:setOn(true)
    end
end

function onTrackerClose()
    if trackerButton then
        trackerButton:setOn(false)
    end
end

-- Wiring --------------------------------------------------------------------

-- One tracker for both boards. A player only ever plays one of them (Bram's is
-- Rookgaard's, Grizzly's wants a vocation), so the tracker follows the board
-- that last reported running tasks, and an empty report from the other board
-- never clears it.
local function onTrackerPayload(code, payload)
    local active = type(payload.active) == 'table' and payload.active or {}
    trackers[code] = {active = active, npc = payload.npc}
    local shown = trackerOpcode and trackers[trackerOpcode]
    if #active > 0 or not shown or trackerOpcode == code or #shown.active == 0 then
        trackerOpcode = code
    end
    local current = trackers[trackerOpcode]
    local maxActive = state and stateOpcode == trackerOpcode and state.maxActive or nil
    refreshTracker(current.active, maxActive, current.npc)

    -- Kills arrive here only, so an open window takes its numbers from it too.
    if state and stateOpcode == code then
        state.active = active
        if window:isVisible() then
            refreshHeader()
            refreshList()
        end
    end
end

local function onOpcode(proto, code, buffer)
    protocol = proto
    local ok, payload = pcall(json.decode, buffer)
    if not ok or type(payload) ~= 'table' then
        return
    end

    if payload.action == 'tracker' then
        onTrackerPayload(code, payload)
        return
    end

    -- Kodiak Adams' daily delivery (dailydelivery.lua), on Grizzly's opcode.
    if payload.action == 'daily' then
        if onDailyPayload then
            onDailyPayload(payload)
        end
        return
    end

    if payload.action ~= 'window' then
        return
    end
    payload = JsonChunks.receive(code, payload, 'tasks')
    if not payload then
        return
    end

    -- A refresh from the board not on screen is dropped; only "open" switches boards.
    if state and stateOpcode ~= code and not payload.open then
        return
    end
    stateOpcode = code
    state = payload
    state.tasks = type(state.tasks) == 'table' and state.tasks or {}
    state.active = type(state.active) == 'table' and state.active or {}
    state.laterRewards = type(state.laterRewards) == 'table' and state.laterRewards or {}

    if payload.open then
        currentTab = #state.active > 0 and 'active' or 'available'
        selectedId = nil
    end
    refreshHeader()
    refreshList()
    if payload.open then
        show()
    end
end

local function onGameStart()
    if not trackerButton then
        trackerButton = modules.game_mainpanel.addToggleButton('huntingTasksTrackerButton', tr('Task Tracker'),
            -- Its own picture (the oak one), so it looks the same in the classic look (Mike, 17 Dec 2026).
            '/images/options/button_tasktracker', toggleTracker)
    end
    tracker:setupOnStart()
    trackerButton:setOn(tracker:isVisible())
end

local function onGameEnd()
    hide()
    state = nil
    stateOpcode = HUNTING_TASKS_OPCODE
    trackers = {}
    trackerOpcode = nil
    protocol = nil
    if tracker then
        tracker:getChildById('contentsPanel'):destroyChildren()
    end
    lastTracker = {}
    if dailyGameEnd then
        dailyGameEnd()
    end
end

function init()
    g_ui.importStyle('huntingtasks')

    window = g_ui.createWidget('HuntingTasksWindow', modules.game_interface.getRootPanel())
    window:hide()
    if dailyInit then
        dailyInit()
    end

    local sortBox = window:getChildById('sortBox')
    for _, label in ipairs(SORTS) do
        sortBox:addOption(label)
    end
    sortBox.onOptionChange = function() refreshList() end

    window:getChildById('taskList').onChildFocusChange = function(_, focused)
        if focused and focused.taskId and focused.taskId ~= selectedId then
            selectedId = focused.taskId
            refreshDetail()
        end
    end

    tracker = g_ui.createWidget('HuntingTasksTracker', modules.game_interface.getRightPanel())
    tracker:setContentMinimumHeight(60)
    tracker:setup()
    tracker:hide()

    Keybind.new("Windows", "Show/hide task tracker", "Alt+T", "")
    Keybind.bind("Windows", "Show/hide task tracker", {{type = KEY_DOWN, callback = toggleTracker}})

    for _, code in ipairs(BOARD_OPCODES) do
        ProtocolGame.registerExtendedOpcode(code, onOpcode)
    end
    connect(g_game, {onGameStart = onGameStart, onGameEnd = onGameEnd})
    if g_game.isOnline() then
        onGameStart()
    end
end

function terminate()
    for _, code in ipairs(BOARD_OPCODES) do
        ProtocolGame.unregisterExtendedOpcode(code)
    end
    disconnect(g_game, {onGameStart = onGameStart, onGameEnd = onGameEnd})
    Keybind.delete("Windows", "Show/hide task tracker")
    if trackerButton then
        trackerButton:destroy()
        trackerButton = nil
    end
    if tracker then
        tracker:destroy()
        tracker = nil
    end
    if window then
        window:destroy()
        window = nil
    end
    if dailyTerminate then
        dailyTerminate()
    end
    protocol = nil
end
