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

function healthManaController:onInit()
    hideWindowBackground(healthManaController.ui)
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
