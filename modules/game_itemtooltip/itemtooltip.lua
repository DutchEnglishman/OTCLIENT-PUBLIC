-- Hover tooltips for items.
--
-- Text is fetched from the server on hover rather than shipped with every
-- item: rarity, item level, upgrade bonuses and refine rolls are per-instance
-- values composed in Lua server-side, and they change as an item is upgraded,
-- so they can't be baked into the item's wire form or cached here without
-- going stale. See OTSERV's data/tooltip/tooltip_core.lua.
--
-- This deliberately does NOT use g_tooltip: that renders a single label in
-- one colour, and each section here needs its own colour.

-- Must match ItemTooltip.OPCODE on the server.
local TOOLTIP_OPCODE = 61

-- Positions use the standard Tibia "container position" encoding:
--   inventory slot -> {x = 65535, y = slot,               z = 0}
--   container slot -> {x = 65535, y = containerId | 0x40, z = slotIndex}
local CONTAINER_POSITION_X = 65535
local CONTAINER_FLAG = 0x40

-- Colour per section tag. Name and rarity are overridden by rarity colour
-- below when the item has one.
local SECTION_COLORS = {
    N = '#FFFFFF', -- name (recoloured by rarity)
    R = '#FFFFFF', -- rarity (recoloured by rarity)
    L = '#A2E2C2', -- item level
    S = '#FFBB22', -- item stats, read across (weapons)
    B = '#FFBB22', -- item stats, one pair per line (everything else)
    I = '#D98CFF', -- implicits: rolled at the drop, no crystal changes them
    P = '#7FD4FF', -- what the sockets add up to
    F = '#5FD35F', -- refine rolls
    A = '#2266FF', -- attributes
    D = '#C8C8C8', -- an ingredient's description (alchemy, cooking)
}
-- A row a corruption changed (the server's Z lines), whatever section it is in.
local CORRUPTED_COLOR = '#8B0000'
-- What a sentence attribute does, under its name while Alt is held.
local ATTRIBUTE_DETAIL_COLOR = '#8FB4FF'

-- Rarity id -> colour, matching the upgrade system's COMMON..LEGENDARY. Only
-- used without the Colors page (modules/game_colors): with it, the player's
-- own rarity colours are used, so the tooltip matches their loot lines.
local RARITY_COLORS = {
    [1] = '#00C000', -- common green
    [2] = '#4080FF', -- rare blue
    [3] = '#A020F0', -- epic purple
    [4] = '#DF7010', -- legendary
}

local function rarityColorOf(rarityId)
    local colors = modules.game_colors
    local color = colors and colors.rarityColor and colors.rarityColor(rarityId)
    return color or RARITY_COLORS[rarityId]
end

-- Render order, and the separator boundaries: one hairline between each pair
-- of adjacent groups that both have content, none within a group. N is absent
-- because the name is drawn in the header row, between the weight and the
-- sprite -- and rarity and item level share the name's group, so they run on
-- underneath it with no rule breaking them up.
local SECTION_GROUPS = {
    { 'R', 'L' },
    { 'S', 'B' },
    { 'M', 'I' },
    { 'K' },
    { 'P' },
    { 'A' },
    { 'F' },
    { 'D' },
}

-- Sockets are drawn, not written: the K section carries a count and each one
-- becomes an icon. Ten to a row, which is also the upgrade system's ceiling
-- (US_CONFIG.MAX_UPGRADE_LEVEL, clamped server-side), so in practice they all
-- sit on one line. The wrap is kept rather than assumed away: raise that
-- ceiling and the eleventh socket starts a second row instead of running off
-- the edge of the tooltip.
local SOCKET_TAG = 'K'
local SOCKETS_PER_ROW = 10

-- The K section arrives as "<total>|<fill>": how many sockets the item has, and
-- one character per filled one, left to right. The characters are the server's
-- SOCKET_KINDS keys (data/sockets/sockets.lua) -- an unknown one falls back to
-- the empty icon rather than drawing nothing, so a client that is a deploy
-- behind still shows the right NUMBER of sockets.
local SOCKET_STYLES = {
    ['1'] = 'ItemTooltipSocketMinorPhysical',
    ['2'] = 'ItemTooltipSocketMajorPhysical',
    ['3'] = 'ItemTooltipSocketMinorLifeSteal',
    ['4'] = 'ItemTooltipSocketMajorLifeSteal',
    -- Elemental Atk / Elemental Pen / Elemental % share purple; both crit gems
    -- share yellow; Fire shares the life steal red; Physical Pen and
    -- Physical % share the physical grey. Colour marks the family, the
    -- tooltip's stat line says which stat -- same trade the server makes by
    -- keeping the kind in the fill character.
    ['5'] = 'ItemTooltipSocketMinorPurple',     -- Minor Elemental (Atk)
    ['6'] = 'ItemTooltipSocketMajorPurple',     -- Major Elemental (Atk)
    ['7'] = 'ItemTooltipSocketMinorPhysical',   -- Minor Physical Pen
    ['8'] = 'ItemTooltipSocketMajorPhysical',   -- Major Physical Pen
    ['9'] = 'ItemTooltipSocketMinorPurple',     -- Minor Elemental Pen
    ['A'] = 'ItemTooltipSocketMajorPurple',     -- Major Elemental Pen
    ['B'] = 'ItemTooltipSocketMinorGreen',      -- Minor Attack Speed
    ['C'] = 'ItemTooltipSocketMajorGreen',      -- Major Attack Speed
    ['D'] = 'ItemTooltipSocketMinorYellow',     -- Minor Critical Chance
    ['E'] = 'ItemTooltipSocketMajorYellow',     -- Major Critical Chance
    ['F'] = 'ItemTooltipSocketMinorYellow',     -- Minor Critical Damage
    ['G'] = 'ItemTooltipSocketMajorYellow',     -- Major Critical Damage
    ['H'] = 'ItemTooltipSocketMinorPurple',     -- Minor Elemental %
    ['I'] = 'ItemTooltipSocketMajorPurple',     -- Major Elemental %
    ['J'] = 'ItemTooltipSocketMinorLifeSteal',  -- Minor Fire
    ['K'] = 'ItemTooltipSocketMajorLifeSteal',  -- Major Fire
    ['L'] = 'ItemTooltipSocketMinorLightGreen', -- Minor Earth
    ['M'] = 'ItemTooltipSocketMajorLightGreen', -- Major Earth
    ['N'] = 'ItemTooltipSocketMinorBlue',       -- Minor Energy
    ['O'] = 'ItemTooltipSocketMajorBlue',       -- Major Energy
    ['P'] = 'ItemTooltipSocketMinorLightBlue',  -- Minor Ice
    ['Q'] = 'ItemTooltipSocketMajorLightBlue',  -- Major Ice
    ['R'] = 'ItemTooltipSocketMinorPink',       -- Minor Recoup
    ['S'] = 'ItemTooltipSocketMajorPink',       -- Major Recoup
    ['T'] = 'ItemTooltipSocketMinorPhysical',   -- Minor Physical %
    ['U'] = 'ItemTooltipSocketMajorPhysical',   -- Major Physical %
    ['V'] = 'ItemTooltipSocketGreater',         -- Greater Gem (two rolled powers)
    ['W'] = 'ItemTooltipSocketMinorYellow',     -- Minor Holy Damage
    ['X'] = 'ItemTooltipSocketMajorYellow',     -- Major Holy Damage
}
local SOCKET_STYLE_EMPTY = 'ItemTooltipSocket'
local SOCKET_WIDTH = 12
local SOCKET_HEIGHT = 10
-- Between icons in a row.
local SOCKET_GAP = 2
-- ABOVE each socket row after the first, never below the last. A trailing gap
-- would land on top of the following separator's own leading gap and seat the
-- block off-centre between the two rules -- 3px of air above it, 6 below.
local SOCKET_ROW_GAP = 3

-- Tags whose lines are "Label: value" pairs, drawn as two columns inside one
-- centred block: names on its left edge, values on its right, so the numbers --
-- and the % after them -- line up down the whole tooltip.
--
-- B and I are absent: a non-weapon's base stats and the implicits are whole
-- lines, each centred on its own ("Arm: 13"), because in a value column a short
-- name sat a long run of blank space away from its number. The server sends the
-- implicits shortest first, so they centre into a widening stack. S is absent too: a weapon's base stats
-- arrive as one bar-joined summary line ("Atk: 47 | Ice: 13 | Def: 48"), which
-- holds several colons and would be torn apart at the wrong one; it gets its
-- own grid below. R and L are out because they sit with the name as the item's
-- identity rather than as a table.
local TWO_COLUMN_TAGS = { F = true, A = true, P = true }

-- The base stats are a grid, not a sentence. The server joins them with " | "
-- (data/tooltip/tooltip_core.lua, extractStats); here they are split back into
-- cells and wrapped STATS_PER_ROW to a row, each row measured on its own cells
-- and centred.
--
-- The columns were shared once, every cell padded out to the widest cell in
-- its column across all rows, so the bars stood in one line down the block.
-- That alignment was paid for in blank space: "Death: 10" beside a long stat
-- on another row grew a run of spaces wide enough to read as a mistake. Rows
-- of unequal width look better than cells of padded width.
local STATS_TAG = 'S'
local STATS_PER_ROW = 3

-- Implicit lines, one M per line in roll order:
-- "<rarity code>|<sign>|<label>|<value>|<inactive>". Every line is drawn in the
-- one implicit colour whatever its rarity, and a negative value is red. A server
-- that sends M also sends the same lines as I for clients from before it, which
-- are then skipped.
local IMPLICIT_TAG = 'M'
-- Shown behind the line while Alt is held. Fixed lines ('f') are no roll and get none.
local IMPLICIT_RARITY_TAGS = { c = '(C)', r = '(R)', v = '(L)', u = '(U)',
    -- A line's tier, on items from V1.14 on (ImplicitsConfig.tierCodes on the server).
    a = '(T1)', b = '(T2)', d = '(T3)', e = '(T4)', g = '(T5)', h = '(T6)', i = '(T7)', j = '(T8)', k = '(T9)', l = '(T10)' }
-- One T per M line, same order: what the line does ("-" = nothing), under it while Alt
-- is held. Broken into rows of this many characters, so it never sets the width alone.
local IMPLICIT_TEXT_TAG = 'T'
local IMPLICIT_TEXT_LENGTH = 58
local IMPLICIT_NEGATIVE_COLOR = '#FF4A4A'
local IMPLICIT_INACTIVE_COLOR = '#808080'
-- The tier behind a line, apart from its value; and with Alt the room above every
-- implicit after the first, so a line and its text stay together.
local IMPLICIT_TIER_COLOR = '#C8C8D0'
local IMPLICIT_ALT_GAP = 6
-- Air on each side of a bar.
local STAT_DIVIDER_GAP = 4

-- Space between the longest label and the value column, and the whole knob for
-- how far apart the two sit: exactly one space of the body font, so the
-- tightest row in a block reads "Arm: 13" rather than "Arm:13". It was zero,
-- which only showed on a row that set both column widths at once -- and after
-- the columns became per-group, every single-row block is such a row.
--
-- Measured, not hardcoded: the body is tahomabd 10, whose space is whatever
-- FreeType's advance rounds to (ttfloader.cpp:242), not the 4px the OTML
-- bitmap fonts use. See getColumnGap below -- it needs the tooltip window,
-- which does not exist yet here.
--
-- Only the row that has BOTH the longest label and the widest value shows this
-- gap; every other row shows it plus the difference in value width, which is
-- what keeps the numbers in one column.
local columnGap = nil

local PADDING = 6
local SPRITE_SIZE = 32
-- Clearance between the name and the sprite in the top row. Only bites on a
-- name long enough to be clamped against the sprite (see gapEnd below); it also
-- counts into the header width, which matters only while the header is the
-- widest thing in the tooltip. To narrow EVERY tooltip, use CONTENT_PAD.
local HEADER_GAP = 2
-- Wider than HEADER_GAP, and only ever seen on the weight side. The name is
-- centred in the window and falls back to this gap solely when it is long
-- enough to be clamped against the weight -- which is where the two used to
-- read as one run-on string.
local WEIGHT_GAP = 9
local SEPARATOR_GAP = 3
local SEPARATOR_BLOCK = SEPARATOR_GAP * 2 + 1
local SEPARATOR_WIDTH_RATIO = 1 / 3
local WEIGHT_COLOR = g_ui.getVariable('textBright')
-- The top row hugs the corners rather than sitting on the body's padding, but
-- has to clear the frame: the background is sliced at image-border 5, and the
-- outline copies reach one pixel further out than the text itself.
local FRAME_INSET_X = 6
local FRAME_INSET_Y = 6
-- Breathing room added to the widest line so text isn't packed against the
-- frame. Additive rather than the multiplier this used to be: scaling grew the
-- slack with the content, so the longest tooltips were also the emptiest.
--
-- Keep it EVEN: it is split across the two sides of the widest line, so an odd
-- value seats that line a pixel off-centre in its own window.
local CONTENT_PAD = 6

-- 1px offsets used to fake a black outline (8 directions = solid edge).
local OUTLINE_OFFSETS = {
    { -1, -1 }, { 0, -1 }, { 1, -1 },
    { -1, 0 },             { 1, 0 },
    { -1, 1 },  { 0, 1 },  { 1, 1 },
}

local tooltipWindow = nil

local nextRequestId = 0
local pending = {}
local hoveredWidget = nil

-- How often the Alt state is sampled while a tooltip is up. Fast enough that
-- the switch reads as instant, and it only runs while one is on screen.
local ALT_POLL_MS = 100
local altPollEvent = nil
local altActive = false
-- The payload and item of the tooltip currently on screen, so the Alt switch
-- redraws it from what the server already sent.
local shownPayload = nil
local shownItem = nil

-- Holding Alt also LOCKS the tooltip: it stops following the cursor, the window
-- takes the mouse, and each socket icon becomes hoverable, showing the gem in it
-- (the server's G lines, one per filled socket in fill order). A hover-out that
-- arrives while locked is remembered rather than obeyed, and carried out when
-- Alt is let go.
local hideOnUnlock = false
local gemWindow = nil
local GEM_NAME_COLOR = '#FFFFFF'

-- Forward declaration: renderTooltip (below) calls this, but it's defined
-- further down next to init(). Lua binds locals at compile time, so without
-- this it would resolve to nil. renderTooltip and hideTooltip are
-- forward-declared for the same reason: the Alt poll above them calls them.
local ensureWidget
local renderTooltip
local hideTooltip

local function positionKey(pos)
    return string.format('%d,%d,%d', pos.x, pos.y, pos.z)
end

local function describeTarget(pos)
    if pos.x ~= CONTAINER_POSITION_X then
        return nil
    end
    if pos.y >= CONTAINER_FLAG then
        return 'container', pos.y - CONTAINER_FLAG, pos.z
    end
    return 'slot', pos.y, 0
end

-- Alt is a MODIFIER, not a key: PlatformWindow::processKeyDown returns as soon
-- as it has folded Alt into keyboardModifiers and never raises a key event
-- (src/framework/platform/platformwindow.cpp), so there is no onKeyDown or
-- onKeyUp to hang the redraw on and the state has to be polled. Only while a
-- tooltip is actually on screen -- hideTooltip takes the cycle down again.
local function stopAltPoll()
    if altPollEvent then
        removeEvent(altPollEvent)
        altPollEvent = nil
    end
end

local function startAltPoll()
    if altPollEvent then
        return
    end

    altPollEvent = cycleEvent(function()
        if not shownPayload or not tooltipWindow or not tooltipWindow:isVisible() then
            return
        end
        if g_keyboard.isAltPressed() ~= altActive then
            if altActive and hideOnUnlock then
                hoveredWidget = nil
                hideTooltip()
                return
            end
            renderTooltip(shownPayload, shownItem)
        end
    end, ALT_POLL_MS)
end

function hideTooltip()
    stopAltPoll()
    shownPayload = nil
    shownItem = nil
    altActive = false
    hideOnUnlock = false
    if gemWindow then
        gemWindow:hide()
    end
    if tooltipWindow then
        tooltipWindow:setPhantom(true)
        tooltipWindow:hide()
    end
end

local function isLocked()
    return altActive and tooltipWindow ~= nil and tooltipWindow:isVisible()
end

local function moveTooltip()
    if not tooltipWindow or not tooltipWindow:isVisible() then
        return
    end

    local pos = g_window.getMousePosition()
    local size = tooltipWindow:getSize()
    local screen = { width = g_window.getWidth(), height = g_window.getHeight() }

    -- Offset from the cursor, flipped when it would run off screen.
    local x = pos.x + 12
    local y = pos.y + 12
    if x + size.width > screen.width then
        x = pos.x - size.width - 4
    end
    if y + size.height > screen.height then
        y = pos.y - size.height - 4
    end

    tooltipWindow:setPosition({ x = math.max(0, x), y = math.max(0, y) })
end

local function followMouse()
    if not isLocked() then
        moveTooltip()
    end
end

-- payload is "<tag>=<text>\t<tag>=<text>..."; A (attributes) repeats.
-- Y (rarity id) and W (weight) drive presentation rather than being body
-- lines, so they come back separately instead of landing in sections.
local function parseSections(payload)
    local sections = {}
    local rarityId = 0
    local weight = nil

    for field in payload:gmatch('[^\t]+') do
        local tag, text = field:match('^(%a)=(.*)$')
        if tag == 'Y' then
            rarityId = tonumber(text) or 0
        elseif tag == 'W' then
            weight = text
        elseif tag then
            sections[tag] = sections[tag] or {}
            sections[tag][#sections[tag] + 1] = text
        end
    end

    return sections, rarityId, weight
end

-- Rows of at most `length` characters, broken between words, the last ones about as
-- long as the first so no single word hangs below the rest.
local function wrapText(text, length)
    local rows = math.ceil(#text / length)
    local target = math.min(length, math.ceil(#text / rows) + 6)
    local pieces, current = {}, ''
    for word in text:gmatch('%S+') do
        if current ~= '' and #current + 1 + #word > target then
            pieces[#pieces + 1] = current
            current = word
        else
            current = current == '' and word or current .. ' ' .. word
        end
    end
    pieces[#pieces + 1] = current
    return pieces
end

-- "Critical Chance: +2%" -> 'Critical Chance:', '+2%'. Every line that has a
-- value is written in this shape by the server (data/tooltip/tooltip_core.lua);
-- the ones that read as whole sentences carry no ": " and come back nil, which
-- is what keeps them on a single line.
--
-- The match is greedy, so a label holding a colon of its own keeps it and only
-- the last ": " separates the columns.
local function splitPair(text)
    local label, value = text:match('^(.+):%s+(.+)$')
    if not label then
        return nil
    end
    return label .. ':', value
end

-- The engine has no text-outline property, and generating a stroked font at
-- runtime hung the client, so the outline is eight 1px black copies. They're
-- created BEFORE the coloured label so they render underneath -- children draw
-- in creation order.
-- style defaults to the body line. The weight passes its own so it can be a
-- size smaller; the outline copies have to use the SAME style, or they would be
-- drawn at a different size than the text they sit behind.
-- The window the current draw goes into: the hover tooltip, or a docked
-- preview (requestPreview). Set by drawTooltip for the length of one draw.
local canvas = nil

local function createOutlinedLabel(text, color, style, parent)
    style = style or 'ItemTooltipLine'
    parent = parent or canvas

    local shadows = {}
    for _, offset in ipairs(OUTLINE_OFFSETS) do
        local shadow = g_ui.createWidget(style, parent)
        shadow:setText(text)
        shadow:setColor('#000000')
        shadows[#shadows + 1] = { widget = shadow, dx = offset[1], dy = offset[2] }
    end

    local label = g_ui.createWidget(style, parent)
    label:setText(text)
    label:setColor(color)

    return { widget = label, shadows = shadows }
end

-- One space of the body font, in pixels. Measured off the font itself by the
-- difference between a spaced and an unspaced pair, because nothing exposes a
-- single glyph's advance to Lua. Measured ONCE -- the face is fixed in the
-- .otui and cannot change at runtime -- and only from inside a render, so the
-- tooltip window it parents the two throwaway labels to already exists.
local function getColumnGap()
    if not columnGap then
        local spaced = g_ui.createWidget('ItemTooltipLine', canvas)
        spaced:setText('x x')
        local tight = g_ui.createWidget('ItemTooltipLine', canvas)
        tight:setText('xx')
        columnGap = math.max(0, spaced:getWidth() - tight:getWidth())
        spaced:destroy()
        tight:destroy()
    end

    return columnGap
end

-- Anchored rather than absolutely positioned so lines follow the window as it
-- tracks the cursor. Anchors don't resize the parent, so there's no feedback
-- into the explicit setSize. width = nil leaves the label at its text width.
local function placeOutlinedLabel(entry, x, y, width)
    for _, shadow in ipairs(entry.shadows) do
        local w = shadow.widget
        if width then
            w:setWidth(width)
        end
        w:addAnchor(AnchorLeft, 'parent', AnchorLeft)
        w:addAnchor(AnchorTop, 'parent', AnchorTop)
        w:setMarginLeft(x + shadow.dx)
        w:setMarginTop(y + shadow.dy)
    end

    local label = entry.widget
    if width then
        label:setWidth(width)
    end
    label:addAnchor(AnchorLeft, 'parent', AnchorLeft)
    label:addAnchor(AnchorTop, 'parent', AnchorTop)
    label:setMarginLeft(x)
    label:setMarginTop(y)
end

local function hideGemPopup()
    if gemWindow then
        gemWindow:hide()
    end
end

-- The hovered socket's gem, in a small window of the tooltip's own style
-- centred above the socket (below it when there is no room above).
local function showGemPopup(socket)
    if not gemWindow or socket:isDestroyed() then
        return
    end

    gemWindow:destroyChildren()

    local entries = {}
    local width, height = 0, 0
    for line in (socket.gemText or 'Empty Socket'):gmatch('[^|]+') do
        local color = #entries == 0 and GEM_NAME_COLOR or SECTION_COLORS.P
        local entry = createOutlinedLabel(line, color, nil, gemWindow)
        entries[#entries + 1] = entry
        width = math.max(width, entry.widget:getWidth())
        height = height + entry.widget:getHeight()
    end

    local innerWidth = width + CONTENT_PAD
    local size = { width = innerWidth + PADDING * 2, height = height + PADDING * 2 }
    gemWindow:setSize(size)

    local y = PADDING
    for _, entry in ipairs(entries) do
        placeOutlinedLabel(entry, PADDING, y, innerWidth)
        y = y + entry.widget:getHeight()
    end

    local rect = socket:getRect()
    local x = rect.x + math.floor((rect.width - size.width) / 2)
    local top = rect.y - size.height - 2
    if top < 0 then
        top = rect.y + rect.height + 2
    end
    x = math.max(0, math.min(x, g_window.getWidth() - size.width))

    gemWindow:setPosition({ x = x, y = top })
    gemWindow:show()
    gemWindow:raise()
end

local function onSocketHover(socket, hovered)
    if hovered then
        showGemPopup(socket)
    else
        hideGemPopup()
    end
end

-- Built in two passes: create-and-measure everything first, size the window
-- once, then place. Nothing here may resize the window from inside a layout
-- pass -- an auto-fitting layout plus an explicit setSize fed back into each
-- other and hung the client.
-- What one row costs vertically. The measuring pass and the placing pass have
-- to agree on this exactly, or the window is sized to a different height than
-- the rows it ends up holding.
local function rowHeight(row)
    if row.sockets then
        return SOCKET_HEIGHT + row.topGap
    end
    if row.cells then
        return row.cells[row.first].widget:getHeight()
    end
    if row.parts then
        return row.parts[1].widget:getHeight() + (row.topGap or 0)
    end

    return (row.entry or row.label).widget:getHeight()
end

-- Draws payload into target and sizes target to fit; false when there was
-- nothing to draw. alt adds the Alt-only extras (ceilings, roll rarities), and
-- liveSockets lets each socket icon be hovered for its gem.
local function drawTooltip(target, payload, item, alt, liveSockets)
    canvas = target
    canvas:destroyChildren()
    hideGemPopup()

    local sections, rarityId, weight = parseSections(payload)
    local rarityColor = rarityColorOf(rarityId)
    if sections[IMPLICIT_TAG] then
        sections.I = nil
    end

    -- Rows a corruption changed: one Z = "<tag>:<i>:<what it did>" per row,
    -- the index counting that tag's rows (for S, the cells of its line). The
    -- text goes under the row while Alt is held; it is empty for a row that is
    -- the corruption's own sentence.
    local corrupted = {}
    for _, spec in ipairs(sections.Z or {}) do
        local tag, n, detail = spec:match('^(%a):(%d+):(.*)$')
        if tag then
            corrupted[tag] = corrupted[tag] or {}
            corrupted[tag][tonumber(n)] = detail
        end
    end
    local function isCorrupted(tag, index)
        return corrupted[tag] ~= nil and corrupted[tag][index] ~= nil
    end
    local function corruptionDetail(tag, index)
        local detail = alt and corrupted[tag] and corrupted[tag][index]
        if detail and detail ~= '' then
            return 'Corrupted: ' .. detail
        end
        return nil
    end

    -- Alt shows each roll's ceiling: the highest that attribute could roll at
    -- the item's current level, already in the line's own unit ("15", "4%").
    -- The server sends one Q per A line in the same order ("-" = no band), so
    -- the two pair by position and the ceiling is folded into the line
    -- itself -- a column of its own would be blank on every other tooltip.
    --
    -- splitPair takes the LAST ': ', so the suffix lands in the value column
    -- beside the number it qualifies rather than breaking the pair.
    -- An attribute that reads as a sentence arrives as its bare name, with the
    -- sentence in E (one per A, same order, "-" = none); the ceiling then
    -- belongs behind the sentence, not behind the name.
    local details = sections.E or {}
    if alt and sections.A and sections.Q then
        for i, text in ipairs(sections.A) do
            local max = sections.Q[i]
            if max and max ~= '-' then
                if details[i] and details[i] ~= '-' then
                    details[i] = details[i] .. ' (' .. max .. ')'
                else
                    sections.A[i] = text .. ' (' .. max .. ')'
                end
            end
        end
    end

    -- Base stats get the highest they could have rolled instead: one X per
    -- base-stat row in order ("-" = not rolled), which is the cells of the
    -- single S line on a weapon and the B lines on everything else.
    if alt and sections.X then
        local function withMax(text, i)
            local max = sections.X[i]
            if max and max ~= '-' then
                return text .. ' (' .. max .. ')'
            end
            return text
        end

        if sections.S and sections.S[1] then
            local cells = {}
            for cell in sections.S[1]:gmatch('[^|]+') do
                cells[#cells + 1] = withMax(cell:match('^%s*(.-)%s*$'), #cells + 1)
            end
            sections.S[1] = table.concat(cells, ' | ')
        elseif sections.B then
            for i, text in ipairs(sections.B) do
                sections.B[i] = withMax(text, i)
            end
        end
    end

    local rows = {}
    local contentWidth = 0
    local contentHeight = 0
    -- One column pair PER GROUP -- the block between two separators -- not one
    -- shared by the whole tooltip. Shared, a group holding a single short row
    -- was padded out to a label it has nothing to do with: a crown armor's
    -- "Arm: 13" sat against the left edge with a run of blank space before the
    -- number, because "Fire Protection:" two groups below set the column. A
    -- separator already breaks the eye's run down the values, so there is
    -- nothing to buy by reaching across one.
    local tables = {}
    -- Widest '|' seen; the same glyph everywhere, so effectively a constant.
    local statDividerWidth = 0

    for _, group in ipairs(SECTION_GROUPS) do
        local groupRows = {}
        -- Shared by every pair row in this group and stamped onto each of
        -- them, so the placing pass reads the block its own row belongs to.
        local groupTable = { labelWidth = 0, valueWidth = 0, width = 0 }
        for _, tag in ipairs(group) do
            for index, text in ipairs(sections[tag] or {}) do
                if tag == SOCKET_TAG then
                    -- Icons, not a line of text: the section carries a count
                    -- and each socket becomes a widget, laid out five to a row.
                    local total, fill = text:match('^(%d+)|(.*)$')
                    local count = tonumber(total) or 0
                    fill = fill or ''

                    for first = 1, count, SOCKETS_PER_ROW do
                        local inRow = math.min(SOCKETS_PER_ROW, count - first + 1)
                        local widgets = {}
                        for i = 1, inRow do
                            -- Filled sockets run from the left, so the socket's
                            -- position in the whole row IS its index into fill.
                            local index = first + i - 1
                            local kind = fill:sub(index, index)
                            local socket = g_ui.createWidget(
                                SOCKET_STYLES[kind] or SOCKET_STYLE_EMPTY, canvas)
                            if liveSockets then
                                socket.gemText = sections.G and sections.G[index]
                                socket:setPhantom(false)
                                connect(socket, { onHoverChange = onSocketHover })
                            end
                            widgets[i] = socket
                        end

                        local rowWidth = inRow * SOCKET_WIDTH + (inRow - 1) * SOCKET_GAP
                        contentWidth = math.max(contentWidth, rowWidth)
                        groupRows[#groupRows + 1] = {
                            sockets = widgets,
                            width = rowWidth,
                            topGap = first > 1 and SOCKET_ROW_GAP or 0,
                        }
                    end
                elseif tag == IMPLICIT_TAG then
                    local code, sign, label, value, inactive =
                        text:match('^(%a)|([%+%-])|([^|]*)|([^|]*)|(%d)$')
                    if code then
                        local rowCorrupted = isCorrupted(IMPLICIT_TAG, index)
                        local color = rowCorrupted and CORRUPTED_COLOR or SECTION_COLORS.I
                        local parts = {}
                        if value ~= '' then
                            parts[1] = createOutlinedLabel(label .. ':', color)
                            parts[2] = createOutlinedLabel(value, (sign == '-' and not rowCorrupted) and IMPLICIT_NEGATIVE_COLOR or color)
                        else
                            parts[1] = createOutlinedLabel(label, color)
                        end
                        if alt and IMPLICIT_RARITY_TAGS[code] then
                            parts[#parts + 1] = createOutlinedLabel(IMPLICIT_RARITY_TAGS[code], IMPLICIT_TIER_COLOR)
                        end
                        if inactive == '1' then
                            parts[#parts + 1] = createOutlinedLabel('(inactive)', IMPLICIT_INACTIVE_COLOR)
                        end
                        local width = (#parts - 1) * getColumnGap()
                        for _, part in ipairs(parts) do
                            width = width + part.widget:getWidth()
                        end
                        contentWidth = math.max(contentWidth, width)
                        groupRows[#groupRows + 1] = { parts = parts, width = width,
                            topGap = alt and index > 1 and IMPLICIT_ALT_GAP or 0 }

                        local detail = alt and (sections[IMPLICIT_TEXT_TAG] or {})[index]
                        if detail and detail ~= '-' then
                            for _, piece in ipairs(wrapText(detail, IMPLICIT_TEXT_LENGTH)) do
                                local entry = createOutlinedLabel(piece, ATTRIBUTE_DETAIL_COLOR)
                                contentWidth = math.max(contentWidth, entry.widget:getWidth())
                                groupRows[#groupRows + 1] = { entry = entry }
                            end
                        end
                    end
                elseif tag == STATS_TAG then
                    local cells = {}
                    for cell in text:gmatch('[^|]+') do
                        local trimmed = cell:match('^%s*(.-)%s*$')
                        if trimmed ~= '' then
                            cells[#cells + 1] = trimmed
                        end
                    end
                    for first = 1, #cells, STATS_PER_ROW do
                        local inRow = math.min(STATS_PER_ROW, #cells - first + 1)
                        -- Every row is measured on its own cells and then
                        -- centred. The columns used to be shared, so each cell
                        -- was padded out to the widest cell in its column
                        -- across the whole block -- which put a run of blank
                        -- space after a short stat ("Death: 10") to reach the
                        -- width of a long one on another line, and read as a
                        -- typo rather than as a table. Bars no longer stand in
                        -- one line down the block; that alignment is what the
                        -- padding was buying.
                        local row = { cells = {}, dividers = {}, first = 1, last = inRow }
                        local width = 0
                        for i = 1, inRow do
                            local entry = createOutlinedLabel(cells[first + i - 1],
                                isCorrupted(STATS_TAG, first + i - 1) and CORRUPTED_COLOR or SECTION_COLORS[STATS_TAG])
                            row.cells[i] = entry
                            width = width + entry.widget:getWidth()
                            -- Bars only BETWEEN two cells of this row.
                            if i > 1 then
                                local divider = createOutlinedLabel('|', SECTION_COLORS[STATS_TAG])
                                row.dividers[i - 1] = divider
                                statDividerWidth = math.max(statDividerWidth, divider.widget:getWidth())
                                width = width + STAT_DIVIDER_GAP * 2 + divider.widget:getWidth()
                            end
                        end
                        row.statWidth = width
                        contentWidth = math.max(contentWidth, width)
                        groupRows[#groupRows + 1] = row

                        -- One line under the row naming each cell the
                        -- corruption moved: "Corrupted: Atk +2, Def -1".
                        local moved = {}
                        for i = 1, inRow do
                            local detail = alt and corrupted[STATS_TAG] and corrupted[STATS_TAG][first + i - 1]
                            if detail and detail ~= '' then
                                local name = cells[first + i - 1]:match('^([^:%d%+%-]+)') or ''
                                moved[#moved + 1] = (name:match('^%s*(.-)%s*$') .. ' ' .. detail):match('^%s*(.-)$')
                            end
                        end
                        if #moved > 0 then
                            local entry = createOutlinedLabel('Corrupted: ' .. table.concat(moved, ', '), CORRUPTED_COLOR)
                            contentWidth = math.max(contentWidth, entry.widget:getWidth())
                            groupRows[#groupRows + 1] = { entry = entry }
                        end
                    end
                else
                    local color = SECTION_COLORS[tag]
                    if (tag == 'N' or tag == 'R') and rarityColor then
                        color = rarityColor
                    end
                    if isCorrupted(tag, index) then
                        color = CORRUPTED_COLOR
                    end

                    local label, value
                    if TWO_COLUMN_TAGS[tag] then
                        label, value = splitPair(text)
                    end

                    if label then
                        local labelEntry = createOutlinedLabel(label, color)
                        local valueEntry = createOutlinedLabel(value, color)
                        groupTable.labelWidth =
                            math.max(groupTable.labelWidth, labelEntry.widget:getWidth())
                        groupTable.valueWidth =
                            math.max(groupTable.valueWidth, valueEntry.widget:getWidth())
                        groupRows[#groupRows + 1] =
                            { label = labelEntry, value = valueEntry, table = groupTable }
                    else
                        local entry = createOutlinedLabel(text, color)
                        contentWidth = math.max(contentWidth, entry.widget:getWidth())
                        -- No value to column off ("Mana Shield", or an attribute
                        -- that reads as a sentence). Still left-aligned with the
                        -- names it sits among rather than centred on its own.
                        groupRows[#groupRows + 1] =
                            { entry = entry, flush = TWO_COLUMN_TAGS[tag] and groupTable or nil }
                    end

                    local detail = tag == 'A' and alt and details[index]
                    if detail and detail ~= '-' then
                        local entry = createOutlinedLabel(detail, ATTRIBUTE_DETAIL_COLOR)
                        contentWidth = math.max(contentWidth, entry.widget:getWidth())
                        groupRows[#groupRows + 1] = { entry = entry, flush = groupTable }
                    end

                    local corruption = corruptionDetail(tag, index)
                    if corruption then
                        local entry = createOutlinedLabel(corruption, CORRUPTED_COLOR)
                        contentWidth = math.max(contentWidth, entry.widget:getWidth())
                        groupRows[#groupRows + 1] = { entry = entry, flush = TWO_COLUMN_TAGS[tag] and groupTable or nil }
                    end
                end
            end
        end

        if #groupRows > 0 then
            if groupTable.labelWidth > 0 then
                groupTable.width =
                    groupTable.labelWidth + getColumnGap() + groupTable.valueWidth
                contentWidth = math.max(contentWidth, groupTable.width)
            else
                -- No pair rows in this group, so there is no block edge for a
                -- sentence row to start at. It is centred on the tooltip like
                -- any other lone line instead.
                for _, row in ipairs(groupRows) do
                    row.flush = nil
                end
            end
            tables[#tables + 1] = groupTable

            -- Only between groups, so no leading rule and none trailing.
            if #rows > 0 then
                rows[#rows + 1] = {
                    separator = g_ui.createWidget('ItemTooltipSeparator', canvas)
                }
                contentHeight = contentHeight + SEPARATOR_BLOCK
            end

            for _, row in ipairs(groupRows) do
                rows[#rows + 1] = row
                contentHeight = contentHeight + rowHeight(row)
            end
        end
    end

    -- Header: weight left, name between, sprite right.
    local weightEntry = weight
        and createOutlinedLabel(weight, WEIGHT_COLOR, 'ItemTooltipWeight') or nil

    local nameText = (sections.N or {})[1]
    local nameEntry = nameText
        and createOutlinedLabel(nameText, rarityColor or SECTION_COLORS.N)
        or nil

    local sprite = nil
    if item then
        sprite = g_ui.createWidget('ItemTooltipSprite', canvas)
        -- A throwaway copy, not the live item: countOrSubType covers both
        -- stack size and subtype (fluid colour, rune charges), which
        -- setItemCount alone would get wrong for non-stackables.
        sprite:setItem(Item.create(item:getId(), item:getCountOrSubType()))
    end

    local leftWidth = weightEntry and weightEntry.widget:getWidth() or 0
    local nameWidth = nameEntry and nameEntry.widget:getWidth() or 0
    local rightWidth = sprite and SPRITE_SIZE or 0

    -- The sprite is NOT counted here. It's a corner ornament that overhangs
    -- the rows beneath it; letting its 32px drive the header height would
    -- reopen the gap between the name and the rarity line under it.
    local headerHeight = 0
    -- One gap per adjacent pair that is actually present, and the two sides are
    -- no longer the same width, so they are counted separately.
    local headerWidth = leftWidth + nameWidth + rightWidth
    if leftWidth > 0 and nameWidth > 0 then
        headerWidth = headerWidth + WEIGHT_GAP
    end
    if rightWidth > 0 and (leftWidth > 0 or nameWidth > 0) then
        headerWidth = headerWidth + HEADER_GAP
    end

    if weightEntry then
        headerHeight = math.max(headerHeight, weightEntry.widget:getHeight())
    end
    if nameEntry then
        headerHeight = math.max(headerHeight, nameEntry.widget:getHeight())
    end


    -- Applied before any placement maths so everything centres in the final
    -- width rather than in the measured one.
    contentWidth = math.max(contentWidth, headerWidth) + CONTENT_PAD

    -- Each group's pair rows are centred as ONE block rather than pinned to the
    -- left edge, so the names stand as far from the left border as the values
    -- do from the right. Computed here because it needs the final contentWidth.
    for _, block in ipairs(tables) do
        block.x = PADDING + math.floor((contentWidth - block.width) / 2)
    end

    -- The sprite overhangs the body by design (see the note above). Any row
    -- that falls within the sprite's height AND reaches under it -- a stats
    -- grid's right column on an amulet, a Greater Gem's right-aligned rolls --
    -- would be drawn through it. Rather than pushing the body down, the
    -- window grows a strip on the RIGHT, sliding the sprite clear, and only by
    -- the largest horizontal overlap found, so nothing gets airier than it
    -- must. Tooltips whose rows stop short of the sprite add zero.
    --
    -- Walks the rows with the same y bookkeeping the placing pass uses below,
    -- so "within the sprite's height" means the same thing in both.
    local spriteStrip = 0
    if sprite then
        local spriteLeft = contentWidth + PADDING * 2 - FRAME_INSET_X - SPRITE_SIZE
        local spriteBottom = FRAME_INSET_Y + SPRITE_SIZE
        local rowY = FRAME_INSET_Y + headerHeight
        for _, row in ipairs(rows) do
            if rowY >= spriteBottom then
                break
            end
            local rightEdge = nil
            if row.separator then
                rowY = rowY + SEPARATOR_BLOCK
            else
                if row.sockets then
                    rightEdge = PADDING + math.floor((contentWidth + row.width) / 2)
                elseif row.cells then
                    rightEdge = PADDING + math.floor((contentWidth + row.statWidth) / 2)
                elseif row.parts then
                    rightEdge = PADDING + math.floor((contentWidth + row.width) / 2)
                elseif row.label then
                    rightEdge = row.table.x + row.table.width
                elseif row.flush then
                    local width = row.entry.widget:getWidth()
                    rightEdge = math.max(PADDING,
                        math.min(row.flush.x, PADDING + contentWidth - width)) + width
                else
                    -- Centred in the content width: its ink ends half its
                    -- text width past the middle.
                    rightEdge = PADDING + math.floor((contentWidth + row.entry.widget:getWidth()) / 2)
                end
                rowY = rowY + rowHeight(row)
            end
            if rightEdge then
                spriteStrip = math.max(spriteStrip, rightEdge + HEADER_GAP - spriteLeft)
            end
        end
    end

    -- Header alone is still worth showing; nothing at all is not.
    if #rows == 0 and headerHeight == 0 then
        return false
    end

    -- The floor keeps the sprite from being clipped on a tooltip with only a
    -- line or two of body.
    local windowWidth = contentWidth + PADDING * 2 + spriteStrip
    local windowHeight = FRAME_INSET_Y + headerHeight + contentHeight + PADDING
    if sprite then
        windowHeight = math.max(windowHeight, FRAME_INSET_Y * 2 + SPRITE_SIZE)
    end

    canvas:setSize({ width = windowWidth, height = windowHeight })

    local y = FRAME_INSET_Y
    if weightEntry then
        placeOutlinedLabel(weightEntry, FRAME_INSET_X, y)
    end
    if nameEntry then
        -- Centred in the window, so it lines up with every body row. The
        -- weight and sprite are rarely the same width, so centring between
        -- them instead would sit the name off-centre by half their difference.
        -- Clamped only so a very long name can't run under either of them.
        local gapStart = weightEntry and (FRAME_INSET_X + leftWidth + WEIGHT_GAP) or PADDING
        local gapEnd = PADDING + contentWidth
        if sprite then
            gapEnd = windowWidth - FRAME_INSET_X - SPRITE_SIZE - HEADER_GAP
        end

        local centered = PADDING + math.floor((contentWidth - nameWidth) / 2)
        placeOutlinedLabel(nameEntry,
            math.max(gapStart, math.min(centered, gapEnd - nameWidth)), y)
    end
    if sprite then
        sprite:addAnchor(AnchorRight, 'parent', AnchorRight)
        sprite:addAnchor(AnchorTop, 'parent', AnchorTop)
        sprite:setMarginRight(FRAME_INSET_X)
        sprite:setMarginTop(FRAME_INSET_Y)
    end
    y = y + headerHeight

    for _, row in ipairs(rows) do
        if row.separator then
            local ruleWidth = math.floor(contentWidth * SEPARATOR_WIDTH_RATIO)
            row.separator:setWidth(ruleWidth)
            row.separator:addAnchor(AnchorLeft, 'parent', AnchorLeft)
            row.separator:addAnchor(AnchorTop, 'parent', AnchorTop)
            row.separator:setMarginLeft(PADDING + math.floor((contentWidth - ruleWidth) / 2))
            row.separator:setMarginTop(y + SEPARATOR_GAP)
            y = y + SEPARATOR_BLOCK
        elseif row.sockets then
            -- Centred on the tooltip's content, not on the row above it, so a
            -- trailing row of three sits under the middle of a row of five
            -- rather than under its left edge.
            local x = PADDING + math.floor((contentWidth - row.width) / 2)
            for i, socket in ipairs(row.sockets) do
                socket:addAnchor(AnchorLeft, 'parent', AnchorLeft)
                socket:addAnchor(AnchorTop, 'parent', AnchorTop)
                socket:setMarginLeft(x + (i - 1) * (SOCKET_WIDTH + SOCKET_GAP))
                socket:setMarginTop(y + row.topGap)
            end
            y = y + rowHeight(row)
        elseif row.cells then
            -- Centred on its own measured width, each cell at its natural
            -- width. A short row is narrower than a long one instead of being
            -- padded out to match it.
            local x = PADDING + math.floor((contentWidth - row.statWidth) / 2)
            for i = 1, row.last do
                if i > 1 then
                    x = x + STAT_DIVIDER_GAP
                    placeOutlinedLabel(row.dividers[i - 1], x, y)
                    x = x + statDividerWidth + STAT_DIVIDER_GAP
                end
                placeOutlinedLabel(row.cells[i], x, y)
                x = x + row.cells[i].widget:getWidth()
            end
            y = y + rowHeight(row)
        elseif row.parts then
            local x = PADDING + math.floor((contentWidth - row.width) / 2)
            for _, part in ipairs(row.parts) do
                placeOutlinedLabel(part, x, y + (row.topGap or 0))
                x = x + part.widget:getWidth() + getColumnGap()
            end
            y = y + rowHeight(row)
        elseif row.label then
            -- Left edge of the block for the name, right edge for the value.
            -- The block, not the tooltip body: the body is as wide as its
            -- widest line and the base-stats summary is usually far wider than
            -- any roll, so aligning to it left a gap the eye could not bridge.
            placeOutlinedLabel(row.label, row.table.x, y)
            placeOutlinedLabel(row.value,
                row.table.x + row.table.width - row.value.widget:getWidth(), y)
            y = y + row.label.widget:getHeight()
        elseif row.flush then
            -- Starts with the names above it, unless it is wider than the
            -- block -- then it is pulled back so it cannot run off the edge.
            local width = row.entry.widget:getWidth()
            placeOutlinedLabel(row.entry,
                math.max(PADDING, math.min(row.flush.x, PADDING + contentWidth - width)), y)
            y = y + row.entry.widget:getHeight()
        else
            placeOutlinedLabel(row.entry, PADDING, y, contentWidth)
            y = y + row.entry.widget:getHeight()
        end
    end

    return true
end

function renderTooltip(payload, item)
    if not ensureWidget() then
        return
    end

    altActive = g_keyboard.isAltPressed()
    -- Locked, the window has to take the mouse, or the item under it would
    -- take the hover and the sockets could never be reached.
    tooltipWindow:setPhantom(not altActive)
    if not drawTooltip(tooltipWindow, payload, item, altActive, altActive) then
        hideTooltip()
        return
    end

    -- Kept so the Alt poll can redraw this same tooltip with the roll
    -- qualities on or off without asking the server again.
    shownPayload = payload
    shownItem = item
    startAltPoll()

    tooltipWindow:show()
    tooltipWindow:raise()
    moveTooltip()
end

-- Docked previews: a tooltip that stays put beside another window and shows one
-- item until told otherwise (the crafting anvil's slot). Same renderer as the
-- hover tooltip, so the two always look alike; Alt redraws it the same way, and
-- its sockets can always be hovered since it never follows the cursor.
-- [widget] = { item, reqId, payload, alt }. A strong table, cleared by
-- clearPreview and at game end: a weak one keyed on widgets crashed the client.
local previews = {}
local previewPoll = nil

function drawPreview(target)
    local preview = previews[target]
    if not preview or target:isDestroyed() then
        previews[target] = nil
        return
    end

    preview.alt = g_keyboard.isAltPressed()
    if preview.payload and drawTooltip(target, preview.payload, preview.item, preview.alt, true) then
        target:show()
    else
        target:destroyChildren()
        target:hide()
    end
end

local function startPreviewPoll()
    if previewPoll then
        return
    end

    previewPoll = cycleEvent(function()
        local alt = g_keyboard.isAltPressed()
        local any = false
        for target, preview in pairs(previews) do
            if target:isDestroyed() then
                previews[target] = nil
            else
                any = true
                if preview.payload and preview.alt ~= alt and target:isVisible() then
                    drawPreview(target)
                end
            end
        end
        if not any then
            removeEvent(previewPoll)
            previewPoll = nil
        end
    end, ALT_POLL_MS)
end

function createPreviewWidget(parent)
    if not ensureWidget() then
        return nil
    end

    local widget = g_ui.createWidget('ItemTooltipWindow', parent or rootWidget)
    widget:setId('itemTooltipPreview')
    -- Takes the mouse, so its sockets can be hovered for their gems.
    widget:setPhantom(false)
    widget:hide()
    return widget
end

-- Asks the server for item's tooltip and draws it into target when it lands.
-- Call again whenever the item may have changed; nil clears the preview.
function requestPreview(target, item)
    if not target or target:isDestroyed() then
        return
    end

    local pos = item and item:getPosition()
    local source, a, b
    if pos then
        source, a, b = describeTarget(pos)
    end
    local protocolGame = g_game.getProtocolGame()
    if not source or not protocolGame then
        clearPreview(target)
        return
    end

    nextRequestId = nextRequestId + 1
    local preview = previews[target] or {}
    preview.item = item
    preview.reqId = nextRequestId
    previews[target] = preview
    pending[nextRequestId] = { preview = target }
    protocolGame:sendExtendedOpcode(TOOLTIP_OPCODE,
        string.format('REQ|%d|%s|%d|%d', nextRequestId, source, a, b))
    startPreviewPoll()
end

function clearPreview(target)
    if not target then
        return
    end

    previews[target] = nil
    if not target:isDestroyed() then
        target:destroyChildren()
        target:hide()
    end
    hideGemPopup()
end

local function onTooltipData(_protocol, opcode, buffer)
    if opcode ~= TOOLTIP_OPCODE then
        return
    end

    local reqId, payload = buffer:match('^RES|(%d+)|(.*)$')
    if not reqId then
        return
    end

    local request = pending[tonumber(reqId)]
    pending[tonumber(reqId)] = nil
    if not request then
        return
    end

    if request.preview then
        local preview = previews[request.preview]
        -- Only the newest request for that preview: an older reply describes
        -- the item as it was before the roll that followed it.
        if preview and preview.reqId == tonumber(reqId) then
            preview.payload = payload ~= '' and payload or nil
            drawPreview(request.preview)
        end
        return
    end

    -- The pointer may have moved on while the reply was in flight -- only
    -- show it if this is still the item under the cursor, otherwise a stale
    -- reply would describe the wrong slot.
    local widget = request.widget
    if not widget or widget:isDestroyed() or widget ~= hoveredWidget then
        return
    end

    if payload == '' then
        hideTooltip()
        return
    end

    renderTooltip(payload, widget:getItem())
end

-- Exposed so other windows paint rarity the same colour this tooltip does,
-- rather than keeping a second copy of the palette that can drift from it.
function getRarityColor(rarityId)
    return rarityColorOf(rarityId)
end

-- Exposed for the chat item-link module (game_itemshare), which has to address
-- an item for the server exactly the way a hover does. A second copy of this
-- encoding would drift from the resolver on the other side.
function describeItemTarget(item)
    if not item then
        return nil
    end

    local pos = item:getPosition()
    if not pos then
        return nil
    end

    return describeTarget(pos)
end

-- Renders a snapshot with no live item behind it: the payload came from a chat
-- link the server froze at share time, so the header sprite is rebuilt from the
-- client id sent alongside it rather than read off a slot.
function showSharedTooltip(payload, clientId, count)
    -- Deliberately not tied to a hovered widget -- a stale hover reply must not
    -- paint over this, and clearHover must not take it away.
    hoveredWidget = nil
    hideOnUnlock = false

    if not payload or payload == '' then
        hideTooltip()
        return
    end

    local item = nil
    if clientId and clientId > 0 then
        item = Item.create(clientId, (count and count > 0) and count or 1)
    end

    renderTooltip(payload, item)
end

function hideSharedTooltip()
    if isLocked() then
        hideOnUnlock = true
        return
    end
    hideTooltip()
end

function requestTooltip(widget)
    hoveredWidget = widget
    if not widget or widget:isDestroyed() or widget:isVirtual() then
        return
    end

    local item = widget:getItem()
    if not item then
        return
    end

    local pos = item:getPosition()
    if not pos then
        return
    end

    local source, a, b = describeTarget(pos)
    if not source then
        -- Ground items aren't addressable by the server resolver; they still
        -- have right-click Look.
        return
    end

    local protocolGame = g_game.getProtocolGame()
    if not protocolGame then
        return
    end

    hideOnUnlock = false
    nextRequestId = nextRequestId + 1
    pending[nextRequestId] = { widget = widget, key = positionKey(pos) }
    protocolGame:sendExtendedOpcode(TOOLTIP_OPCODE,
        string.format('REQ|%d|%s|%d|%d', nextRequestId, source, a, b))
end

function clearHover(widget)
    if hoveredWidget == widget then
        -- Leaving the item is how the mouse gets to the sockets, so a locked
        -- tooltip stays until Alt is released.
        if isLocked() then
            hideOnUnlock = true
            return
        end
        hoveredWidget = nil
        hideTooltip()
    end
end

-- Everything below is built on FIRST USE, not at module load. An earlier
-- version did it in init() and the client froze during startup with an empty
-- log -- module load runs before the log is flushed, so anything slow or
-- fatal there is both invisible and unrecoverable. Doing it lazily means a
-- failure costs one missing tooltip and a log line instead of the client.
-- Runtime TTF stroking is DISABLED.
--
-- Assigns the forward-declared local above.
function ensureWidget()
    if tooltipWindow and not tooltipWindow:isDestroyed() then
        return true
    end

    local ok, err = pcall(function()
        -- The .otui defines styles only (no root widget to display), so it
        -- must be imported before createWidget can resolve them.
        g_ui.importStyle('itemtooltip')
        tooltipWindow = g_ui.createWidget('ItemTooltipWindow', rootWidget)
        tooltipWindow:hide()
        gemWindow = g_ui.createWidget('ItemTooltipWindow', rootWidget)
        gemWindow:setId('itemTooltipGemWindow')
        gemWindow:hide()
        connect(rootWidget, { onMouseMove = followMouse })
    end)

    if not ok then
        g_logger.error('[ItemTooltip] failed to build tooltip widget: ' .. tostring(err))
        tooltipWindow = nil
        return false
    end

    return true
end

-- A request whose reply never lands -- the game ended while it was in flight --
-- would otherwise sit in `pending` for the life of the client, one entry per
-- such hover.
local function onGameEnd()
    hideTooltip()
    pending = {}
    hoveredWidget = nil
    previews = {}
    removeEvent(previewPoll)
    previewPoll = nil
end

function init()
    ProtocolGame.registerExtendedOpcode(TOOLTIP_OPCODE, onTooltipData)
    connect(g_game, { onGameEnd = onGameEnd })
end

function terminate()
    ProtocolGame.unregisterExtendedOpcode(TOOLTIP_OPCODE)
    disconnect(g_game, { onGameEnd = onGameEnd })
    stopAltPoll()
    removeEvent(previewPoll)
    previewPoll = nil
    previews = {}
    shownPayload = nil
    shownItem = nil

    -- onMouseMove is only connected once the widget is built (lazily, on
    -- first tooltip), so only disconnect it if that actually happened.
    if tooltipWindow then
        disconnect(rootWidget, { onMouseMove = followMouse })
        if not tooltipWindow:isDestroyed() then
            tooltipWindow:destroy()
        end
        tooltipWindow = nil
    end
    if gemWindow then
        if not gemWindow:isDestroyed() then
            gemWindow:destroy()
        end
        gemWindow = nil
    end
    hideOnUnlock = false
    altActive = false
    pending = {}
    hoveredWidget = nil
end
