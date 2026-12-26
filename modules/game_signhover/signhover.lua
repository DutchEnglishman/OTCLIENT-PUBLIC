-- Shows the text of a sign on a board that looks like that sign, while the mouse rests
-- on it. A long text shows its first lines; holding Alt shows all of it.
--
-- 8.60 does not send a map item's text to the client, so it is asked for over
-- extended opcode 112 (server: data/scripts/sign_hover/sign_hover.lua):
--   client -> server  "x:y:z"
--   server -> client  "x:y:z|text", text empty when there is nothing to read
-- The client cannot tell which items carry text, so it asks about any tile with
-- a fixed (not pickupable) object once the mouse rests on it, and remembers the
-- answer, empty ones included. Only signs on the player's own floor are read.
--
-- The looks (pictures, sizes, colours, which item has which) are in looks.lua.

local OPCODE = 112
local POLL_MS = 50
-- The server is asked early, so the answer is there when the board may show.
local ASK_MS = 150
-- How long the mouse has to stay on a sign. Shorter is too much in a city.
local SHOW_MS = 500
local CACHE_MS = 30000
-- After this long a question the server never answered may be asked again.
local RETRY_MS = 3000

-- A text of more lines than MAX_LINES shows its first SHORT_LINES and MORE_TEXT.
local MAX_LINES = 4
local SHORT_LINES = 3
local MORE_TEXT = 'Read more...(Alt)'

local LINE_HEIGHT = 13
-- Space between the sign and its board.
local GAP = 6
local PLAIN = { font = 'verdana-11px-rounded', color = '#dfdfdf', wrap = 230 }
local WHOLE_TILE = { nil, nil, 0, 0, 32, 32 }

local board = nil
local ruler = nil
local pollEvent = nil
local answers = {} -- [tile key] = { text, time }
local asked = {}   -- [tile key] = time of the last question
local hoverKey = nil
local hoverSince = 0

local function keyOf(pos)
    return pos.x .. ':' .. pos.y .. ':' .. pos.z
end

local function hideBoard()
    if board then
        board:destroy()
        board = nil
    end
end

local function reset()
    hideBoard()
    answers = {}
    asked = {}
    hoverKey = nil
end

local function mayHaveText(tile)
    for _, item in ipairs(tile:getItems()) do
        if not item:isGround() and not item:isGroundBorder() and not item:isPickupable() then
            return true
        end
    end
    return false
end

local function signOn(tile)
    for _, item in ipairs(tile:getItems()) do
        local sign = SignItems[item:getId()]
        if sign then
            return sign
        end
    end
    return nil
end

-- The tile whose sign the mouse is on, and that sign's line in SignItems if it has one.
-- Many signs are drawn up and left of their own tile, so the picture is tried first.
-- Nil when the tile is on another floor or a window or the chat is in between.
local function hoveredTile(map)
    local mousePos = g_window.getMousePosition()
    if rootWidget:recursiveGetChildByPos(mousePos, false) ~= map then
        return nil
    end
    local tile = map:getTile(mousePos)
    local player = g_game.getLocalPlayer()
    if not tile or not player or tile:getPosition().z ~= player:getPosition().z then
        return nil
    end

    local pos = tile:getPosition()
    local camera = map:getCameraPosition()
    local centerX, centerY, tileSize = getPlayerScreenCenter(map)
    if tileSize > 0 then
        for _, step in ipairs({ { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
            local signPos = { x = pos.x + step[1], y = pos.y + step[2], z = pos.z }
            local signTile = g_map.getTile(signPos)
            local sign = signTile and signOn(signTile)
            if sign then
                local x = ((mousePos.x - centerX) / tileSize + camera.x - signPos.x) * 32 + 16
                local y = ((mousePos.y - centerY) / tileSize + camera.y - signPos.y) * 32 + 16
                if x >= sign[3] and x <= sign[5] and y >= sign[4] and y <= sign[6] then
                    return signTile, sign
                end
            end
        end
    end
    return tile, signOn(tile)
end

local function widthOf(text)
    if text == '' then
        return 0
    end
    ruler:setText(text)
    return ruler:getTextSize().width
end

-- The text cut into lines that fit the look, measured in its own font.
local function wrapText(text, look)
    ruler:setFont(look.font)
    local lines = {}
    text = text:gsub('\r', ''):gsub('\t', ' ')
    for paragraph in (text .. '\n'):gmatch('(.-)\n') do
        local line = ''
        for word in paragraph:gmatch('%S+') do
            -- A single word that is too wide is cut where it has to be.
            while widthOf(word) > look.wrap do
                if line ~= '' then
                    table.insert(lines, line)
                    line = ''
                end
                local n = #word - 1
                while n > 1 and widthOf(word:sub(1, n)) > look.wrap do
                    n = n - 1
                end
                table.insert(lines, word:sub(1, n))
                word = word:sub(n + 1)
            end
            local longer = line == '' and word or line .. ' ' .. word
            if widthOf(longer) > look.wrap then
                table.insert(lines, line)
                line = word
            else
                line = longer
            end
        end
        table.insert(lines, line)
    end
    while #lines > 1 and lines[#lines] == '' do
        table.remove(lines)
    end
    while #lines > 1 and lines[1] == '' do
        table.remove(lines, 1)
    end
    return lines
end

local function shorten(lines, look)
    if #lines <= MAX_LINES then
        return lines
    end
    local short = {}
    for i = 1, SHORT_LINES do
        short[i] = lines[i]
    end
    while short[#short] == '' do
        table.remove(short)
    end
    local last = short[#short]:gsub('[%.,;: ]+$', '')
    while widthOf(last .. '...') > look.wrap and last:find(' ') do
        last = last:gsub('%s+%S*$', ''):gsub('[%.,;: ]+$', '')
    end
    short[#short] = last .. '...'
    table.insert(short, '')
    table.insert(short, MORE_TEXT)
    return short
end

-- The smallest board of this look that holds the lines, nil when none does.
local function boxFor(look, lineCount, width)
    for step, box in ipairs(look.boxes[lineCount] or {}) do
        if box and look.steps[step] >= width then
            return box
        end
    end
    return nil
end

local function addLine(text, look, color, x, y)
    local label = g_ui.createWidget('SignHoverLine', board)
    label:setFont(look.font)
    label:setColor(color)
    label:setText(text)
    label:addAnchor(AnchorLeft, 'parent', AnchorLeft)
    label:addAnchor(AnchorTop, 'parent', AnchorTop)
    label:setMarginLeft(x)
    label:setMarginTop(y)
end

local function buildBoard(map, sign, text, full)
    local look = sign and SignLooks[sign[1]]
    local lines, widths, width, box
    local function measure(style)
        lines = wrapText(text, style)
        if not full then
            lines = shorten(lines, style)
        end
        widths, width = {}, 0
        for i, line in ipairs(lines) do
            widths[i] = widthOf(line)
            width = math.max(width, widths[i])
        end
    end

    if look then
        measure(look)
        box = boxFor(look, #lines, width)
    end

    local textY
    if box then
        board = g_ui.createWidget('SignHoverBoard', map)
        board:setSize({ width = box[3] * 2, height = box[4] * 2 })
        board:setImageSource('/game_signhover/images/' .. sign[1])
        board:setImageClip({ x = box[1], y = box[2], width = box[3], height = box[4] })
        textY = box[5]
        if sign[2] then
            local icon = g_ui.createWidget('SignHoverIcon', board)
            icon:setImageClip({ x = SignIcons[sign[2]] * 34, y = 0, width = 34, height = 34 })
            icon:addAnchor(AnchorLeft, 'parent', AnchorLeft)
            icon:addAnchor(AnchorTop, 'parent', AnchorTop)
            icon:setMarginLeft(box[3] - 16)
            icon:setMarginTop(textY - 36)
        end
    else
        look = PLAIN
        measure(look)
        board = g_ui.createWidget('SignHoverPlain', map)
        board:setSize({ width = width + 32, height = LINE_HEIGHT * #lines + 26 })
        textY = 12
    end

    -- The outlined font's letters sit a pixel lower in their cells than the plain one's.
    local lift = look.font == 'verdana-11px-rounded' and -1 or 0
    for i, line in ipairs(lines) do
        if line ~= '' then
            local x = math.floor((board:getWidth() - widths[i]) / 2) + (look.textX or 0)
            local y = textY + LINE_HEIGHT * (i - 1) + lift
            if look.shadow then
                addLine(line, look, look.shadow, x + 2, y + 1)
            end
            addLine(line, look, look.color, x, y)
        end
    end
end

local function showBoard(map, pos, sign, text)
    local full = g_keyboard.isAltPressed()
    if not board or board.signText ~= text or board.signFull ~= full or board.sign ~= sign then
        hideBoard()
        buildBoard(map, sign, text, full)
        board.signText = text
        board.signFull = full
        board.sign = sign
    end

    -- Above the sign, or below it when there is no room, kept inside the map.
    local art = sign or WHOLE_TILE
    local camera = map:getCameraPosition()
    local centerX, centerY, tileSize = getPlayerScreenCenter(map)
    local left = centerX + (pos.x - camera.x - 0.5) * tileSize
    local top = centerY + (pos.y - camera.y - 0.5) * tileSize
    local rect = map:getRect()
    local width, height = board:getWidth(), board:getHeight()
    local x = left + (art[3] + art[5]) / 64 * tileSize - width / 2
    local y = top + art[4] / 32 * tileSize - GAP - height
    if y < rect.y then
        local below = top + art[6] / 32 * tileSize + GAP
        if below + height <= rect.y + rect.height then
            y = below
        end
    end
    x = math.max(rect.x, math.min(x, rect.x + rect.width - width))
    y = math.max(rect.y, math.min(y, rect.y + rect.height - height))
    board:setPosition({ x = math.floor(x), y = math.floor(y) })
end

local function poll()
    local map = modules.game_interface.getMapPanel()
    if not map or not g_game.isOnline() then
        hideBoard()
        return
    end

    -- Settings > Interface > "Show the text of a sign when the mouse is on it".
    if not modules.client_options.getOption('showSignText') then
        hoverKey = nil
        hideBoard()
        return
    end

    local tile, sign = hoveredTile(map)
    if not tile or not mayHaveText(tile) then
        hoverKey = nil
        hideBoard()
        return
    end

    local now = g_clock.millis()
    local pos = tile:getPosition()
    local key = keyOf(pos)
    if key ~= hoverKey then
        hoverKey = key
        hoverSince = now
        hideBoard()
    end
    if now - hoverSince < ASK_MS then
        return
    end

    local answer = answers[key]
    if not answer or answer.text == '' then
        hideBoard()
    elseif now - hoverSince >= SHOW_MS then
        showBoard(map, pos, sign, answer.text)
    end

    if (not answer or now - answer.time > CACHE_MS) and (not asked[key] or now - asked[key] > RETRY_MS) then
        local protocol = g_game.getProtocolGame()
        if protocol then
            asked[key] = now
            protocol:sendExtendedOpcode(OPCODE, key)
        end
    end
end

local function onSignText(protocol, opcode, buffer)
    local key, text = buffer:match('^(%d+:%d+:%d+)|(.*)$')
    if key then
        asked[key] = nil
        if not text:find('%S') then
            text = ''
        end
        answers[key] = { text = text, time = g_clock.millis() }
    end
end

local function onGameStart()
    reset()
    removeEvent(pollEvent)
    pollEvent = cycleEvent(poll, POLL_MS)
end

local function onGameEnd()
    removeEvent(pollEvent)
    pollEvent = nil
    reset()
end

function init()
    g_ui.importStyle('signhover')
    ruler = g_ui.createWidget('SignHoverLine', rootWidget)
    ruler:setVisible(false)
    ProtocolGame.registerExtendedOpcode(OPCODE, onSignText)
    connect(g_game, { onGameStart = onGameStart, onGameEnd = onGameEnd })
    if g_game.isOnline() then
        onGameStart()
    end
end

function terminate()
    disconnect(g_game, { onGameStart = onGameStart, onGameEnd = onGameEnd })
    ProtocolGame.unregisterExtendedOpcode(OPCODE)
    onGameEnd()
    if ruler then
        ruler:destroy()
        ruler = nil
    end
end
