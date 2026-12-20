local iconTopMenu = nil
local function healthManaEvent()
    local player = g_game.getLocalPlayer()
    if not player then
        return
    end

    healthManaController.ui.health.text:setText(player:getHealth())
    healthManaController.ui.health.current:setWidth(math.max(12, math.ceil(
        (healthManaController.ui.health.total:getWidth() * player:getHealth()) / player:getMaxHealth())))

    healthManaController.ui.mana.text:setText(player:getMana())
    local maxMana = player:getMaxMana()
    local manaWidth = 0
    if maxMana > 0 then
        manaWidth = math.ceil((healthManaController.ui.mana.total:getWidth() * player:getMana()) / maxMana)
    end
    healthManaController.ui.mana.current:setWidth(math.max(12, manaWidth))
end

healthManaController = Controller:new()
healthManaController:setUI('healthinfo', modules.game_interface.getMainRightPanel())

-- TSR (Dec 2026): no window background behind the health and mana bars, so
-- they stand on the map (or the side panel) by themselves. Only hidden: the
-- side panel opacity option still finds it, and the window is still a window
-- (it catches clicks and can be dragged as before).
local function hideWindowBackground(window)
    for _, background in ipairs(window:recursiveGetChildrenByStyleName('PhantomMiniWindowBackground')) do
        background:hide()
    end
end

-- TSR (17 Dec 2026, Mike): the background is back AROUND the bars, cut out where
-- the two bars are, so the space around them follows the "Side panel opacity"
-- slider while the inside of each bar always shows the map. The pieces use the
-- same PhantomMiniWindowBackground style (so the slider finds them).
--
-- 20 Dec 2026: every piece is ANCHORED to the window, the health/mana rows or
-- the bar ("total") itself, so the UI layout keeps them in place. They used to
-- be placed by hand from the bars' coordinates, and when a bar moved a little
-- after that, a 2 px strip of map showed under the health bar.
local function makePiece(parent, anchors, size)
    -- Made inside its parent (its style anchors to the parent: made loose, it
    -- logged 'cannot create anchor, there is no parent widget'), then put behind
    -- everything else in that parent.
    local piece = g_ui.createWidget('PhantomMiniWindowBackground', parent)
    piece:breakAnchors()
    for _, a in ipairs(anchors) do
        piece:addAnchor(a[1], a[2], a[3])
        if a[4] then
            if a[1] == AnchorTop then piece:setMarginTop(a[4])
            elseif a[1] == AnchorBottom then piece:setMarginBottom(a[4]) end
        end
    end
    if size then
        piece:setSize(size)
    end
    parent:lowerChild(piece)
    return piece
end

local function buildBarCutout(row)
    -- Left and right of the bar (the full row height), and above and below it.
    makePiece(row, { { AnchorLeft, 'parent', AnchorLeft }, { AnchorRight, 'total', AnchorLeft },
        { AnchorTop, 'parent', AnchorTop }, { AnchorBottom, 'parent', AnchorBottom } })
    makePiece(row, { { AnchorLeft, 'total', AnchorRight }, { AnchorRight, 'parent', AnchorRight },
        { AnchorTop, 'parent', AnchorTop }, { AnchorBottom, 'parent', AnchorBottom } })
    makePiece(row, { { AnchorLeft, 'total', AnchorLeft }, { AnchorRight, 'total', AnchorRight },
        { AnchorTop, 'parent', AnchorTop }, { AnchorBottom, 'total', AnchorTop } })
    makePiece(row, { { AnchorLeft, 'total', AnchorLeft }, { AnchorRight, 'total', AnchorRight },
        { AnchorTop, 'total', AnchorBottom }, { AnchorBottom, 'parent', AnchorBottom } })
    -- The bars have rounded ends (hitpoints/mana_bar_outline.png, 11 px high): in
    -- each corner 3, 2 and 1 pixels on the top and bottom three rows lie outside
    -- the outline. Without pieces there the map showed through while walking.
    for dy, len in ipairs({ 3, 2, 1 }) do
        local size = { width = len, height = 1 }
        local m = dy - 1
        makePiece(row, { { AnchorTop, 'total', AnchorTop, m }, { AnchorLeft, 'total', AnchorLeft } }, size)
        makePiece(row, { { AnchorTop, 'total', AnchorTop, m }, { AnchorRight, 'total', AnchorRight } }, size)
        makePiece(row, { { AnchorBottom, 'total', AnchorBottom, m }, { AnchorLeft, 'total', AnchorLeft } }, size)
        makePiece(row, { { AnchorBottom, 'total', AnchorBottom, m }, { AnchorRight, 'total', AnchorRight } }, size)
    end
end

local function buildCutout(window)
    -- Window level, around the two rows: above, left and right margins, between
    -- the rows and below.
    makePiece(window, { { AnchorLeft, 'parent', AnchorLeft }, { AnchorRight, 'parent', AnchorRight },
        { AnchorTop, 'parent', AnchorTop }, { AnchorBottom, 'health', AnchorTop } })
    makePiece(window, { { AnchorLeft, 'parent', AnchorLeft }, { AnchorRight, 'health', AnchorLeft },
        { AnchorTop, 'health', AnchorTop }, { AnchorBottom, 'parent', AnchorBottom } })
    makePiece(window, { { AnchorLeft, 'health', AnchorRight }, { AnchorRight, 'parent', AnchorRight },
        { AnchorTop, 'health', AnchorTop }, { AnchorBottom, 'parent', AnchorBottom } })
    makePiece(window, { { AnchorLeft, 'health', AnchorLeft }, { AnchorRight, 'health', AnchorRight },
        { AnchorTop, 'health', AnchorBottom }, { AnchorBottom, 'mana', AnchorTop } })
    makePiece(window, { { AnchorLeft, 'health', AnchorLeft }, { AnchorRight, 'health', AnchorRight },
        { AnchorTop, 'mana', AnchorBottom }, { AnchorBottom, 'parent', AnchorBottom } })
    buildBarCutout(window.health)
    buildBarCutout(window.mana)
end

function healthManaController:onInit()
    hideWindowBackground(healthManaController.ui)
    buildCutout(healthManaController.ui)
end

function healthManaController:onTerminate()
    if iconTopMenu then
        iconTopMenu:destroy()
        iconTopMenu = nil
    end
end

function healthManaController:onGameStart()
    healthManaController:registerEvents(LocalPlayer, {
        onHealthChange = healthManaEvent,
        onManaChange = healthManaEvent
    }):execute()

    -- make sure this window is docked in the right side panel by default even
    -- when there is no saved position for it (e.g. a fresh/clean client cache)
    local mainRightPanel = modules.game_interface.getMainRightPanel()
    if mainRightPanel and not mainRightPanel:hasChild(healthManaController.ui) then
        mainRightPanel:insertChild(2, healthManaController.ui)
        healthManaController.ui:show()
    end
end

function extendedView(extendedView)
    if extendedView then
        if not iconTopMenu then
            iconTopMenu = modules.client_topmenu.addTopRightToggleButton('healthMana', tr('Show health'),
                '/images/topbuttons/healthinfo', toggle)
            iconTopMenu:setOn(healthManaController.ui:isVisible())
            -- See game_inventory/inventory.lua: 2px black outline that only
            -- appeared in extended view. Removed here too.
            healthManaController.ui:setBorderWidth(0)
        end
    else
        if iconTopMenu then
            iconTopMenu:destroy()
            iconTopMenu = nil
        end
        healthManaController.ui:setBorderColor('alpha')
        healthManaController.ui:setBorderWidth(0)
        local mainRightPanel = modules.game_interface.getMainRightPanel()
        if not mainRightPanel:hasChild(healthManaController.ui) then
            mainRightPanel:insertChild(2, healthManaController.ui)
        end
        healthManaController.ui:show()
    end
    -- hp/minimap/equipment are always freely draggable now that they share
    -- the merged right side panel (no separate locked "main" container).
    healthManaController.ui.moveOnlyToMain = false
end

function toggle()
    if iconTopMenu:isOn() then
        healthManaController.ui:hide()
        iconTopMenu:setOn(false)
    else
        healthManaController.ui:show()
        iconTopMenu:setOn(true)
    end
end
