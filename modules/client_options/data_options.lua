-- One slider per on-screen message label (Settings > Interface > Messages):
-- pixels moved up from where game_textmessage places it, 0 being that place.
-- The action runs before setOption stores the value, so it hands the value on.
local function messageOffset(target, label)
    return {
        value = 0,
        action = function(value, options, controller, panels, extraWidgets)
            local panel = panels.interfaceMessages
            local widget = panel and panel:recursiveGetChildById('messageOffset_' .. target)
            if widget then
                local where = value == 0 and 'default' or
                    string.format('%d px %s', math.abs(value), value > 0 and 'higher' or 'lower')
                widget:setText(label .. ': ' .. where)
            end
            local textmessage = modules.game_textmessage
            if textmessage and textmessage.setLabelOffset then
                textmessage.setLabelOffset(target, value, controller.ui ~= nil and controller.ui:isVisible())
            end
        end
    }
end

-- The opacity sliders live on Settings > Interface > Appearance (game_colors),
-- which is built later and rebuilt on every profile switch; the label is found
-- on whichever page has it, and that page sets it again when it is built.
local function setSliderText(panels, id, text)
    for _, panel in pairs(panels) do
        local widget = panel.recursiveGetChildById and panel:recursiveGetChildById(id)
        if widget then
            widget:setText(text)
        end
    end
end

return {
    messageOffset_hotkeyLabel         = messageOffset('hotkeyLabel', 'Hotkey use'),
    messageOffset_lowCenterLabel      = messageOffset('lowCenterLabel', 'Warnings'),
    messageOffset_middleCenterLabel   = messageOffset('middleCenterLabel', 'Game messages'),
    messageOffset_highCenterLabel     = messageOffset('highCenterLabel', 'Look and loot'),
    messageOffset_raidLabel           = messageOffset('raidLabel', 'Raids'),
    messageOffset_privateLabel        = messageOffset('privateLabel', 'Private messages'),
    messageOffset_statusLabel         = messageOffset('statusLabel', 'Status line'),
    vsync                             = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            g_window.setVerticalSync(value)
        end
    },
    showFps                           = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            modules.client_topmenu.setFpsVisible(value)
        end
    },
    showPing                          = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            modules.client_topmenu.setPingVisible(value)
        end
    },
    fullscreen                        = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            g_window.setFullscreen(value)
        end
    },
    classicControl                    = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            -- Update the mouseControlMode based on this option
            -- 0 = Regular Controls, 1 = Classic Controls, 2 = Left Smart-Click
            local mouseControlMode = 0
            if value == true then
                mouseControlMode = 1 -- Classic Controls
            elseif options.smartLeftClick.value == true then
                mouseControlMode = 2 -- Left Smart-Click
            else
                mouseControlMode = 0 -- Regular Controls
            end
            
            -- Update the value in options table first
            options.mouseControlMode.value = mouseControlMode
            
            -- Then update settings
            g_settings.set('mouseControlMode', mouseControlMode)
            
            -- Update loot control visibility (only visible for Classic Controls)
            local lootControlModeCombobox = panels.generalPanel:recursiveGetChildById('lootControlMode')
            if lootControlModeCombobox then
                lootControlModeCombobox:setVisible(mouseControlMode == 1)
            end
            
            -- Update the combobox UI
            local mouseControlModeCombobox = panels.generalPanel:recursiveGetChildById('mouseControlMode')
            if mouseControlModeCombobox then
                mouseControlModeCombobox:setCurrentOption(mouseControlMode, true)
            end
        end
    },
    smartLeftClick                    = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            -- Update the mouseControlMode based on this option
            -- 0 = Regular Controls, 1 = Classic Controls, 2 = Left Smart-Click
            local mouseControlMode = 0
            if options.classicControl.value == true then
                mouseControlMode = 1 -- Classic Controls
            elseif value == true then
                mouseControlMode = 2 -- Left Smart-Click
            else
                mouseControlMode = 0 -- Regular Controls
            end
            
            -- Update the value in options table first
            options.mouseControlMode.value = mouseControlMode
            
            -- Then update settings
            g_settings.set('mouseControlMode', mouseControlMode)
            
            -- Update loot control visibility (only visible for Classic Controls)
            local lootControlModeCombobox = panels.generalPanel:recursiveGetChildById('lootControlMode')
            if lootControlModeCombobox then
                lootControlModeCombobox:setVisible(mouseControlMode == 1)
            end
            
            -- Update the combobox UI
            local mouseControlModeCombobox = panels.generalPanel:recursiveGetChildById('mouseControlMode')
            if mouseControlModeCombobox then
                mouseControlModeCombobox:setCurrentOption(mouseControlMode, true)
            end
        end
    },
    mouseControlMode                  = {
        value = 1, -- Default to "Classic Controls"
        action = function(value, options, controller, panels, extraWidgets)
            -- Update the underlying options values first
            -- 0 = Regular Controls, 1 = Classic Controls, 2 = Left Smart-Click
            if value == 0 then
                options.classicControl.value = false
                options.smartLeftClick.value = false
                g_settings.set('classicControl', false)
                g_settings.set('smartLeftClick', false)
            elseif value == 1 then
                options.classicControl.value = true
                options.smartLeftClick.value = false
                g_settings.set('classicControl', true)
                g_settings.set('smartLeftClick', false)
            elseif value == 2 then
                options.classicControl.value = false
                options.smartLeftClick.value = true
                g_settings.set('classicControl', false)
                g_settings.set('smartLeftClick', true)
            end
            
            -- Schedule UI updates to ensure they happen after value updates
            scheduleEvent(function()
                -- Update the mouseControlMode combobox
                local mouseControlModeCombobox = panels.generalPanel:recursiveGetChildById('mouseControlMode')
                if mouseControlModeCombobox then
                    -- Force the combobox to select the right option
                    for i = 0, 2 do
                        if i == value then
                            mouseControlModeCombobox:setCurrentOptionByData(i)
                            break
                        end
                    end
                end
                
                -- Update loot control mode visibility (only visible for Classic Controls)
                local lootControlModeCombobox = panels.generalPanel:recursiveGetChildById('lootControlMode')
                if lootControlModeCombobox then
                    lootControlModeCombobox:setVisible(value == 1)
                end
            end, 50)
        end
    },
    lootControlMode                   = {
        value = 0, -- Default to "Loot: Right"
        action = function(value, options, controller, panels, extraWidgets)
            -- We need a small delay to ensure the UI updates correctly
            scheduleEvent(function()
                -- Update the lootControlMode combobox - get it fresh each time
                local lootControlModeCombobox = panels.generalPanel:recursiveGetChildById('lootControlMode')
                if lootControlModeCombobox then
                    -- Force the combobox to select the right option
                    for i = 0, 2 do
                        if i == value then
                            lootControlModeCombobox:setCurrentOptionByData(i)
                            break
                        end
                    end
                end
            end, 50)
        end
    },
    returnDisablesChat                = false,
    turnCharacterWithShiftWASD        = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            -- setOption applies option.value after this action callback,
            -- so defer to use the updated value and avoid inverted behavior.
            scheduleEvent(function()
                if modules and modules.game_console and modules.game_console.applyTurnModifierSetting then
                    modules.game_console.applyTurnModifierSetting()
                end
            end)
        end
    },
    smartWalk                         = false,
    autoChaseOverride                 = true,
    talkOnRightClick                  = false,
    disableRightClickWalk             = true,
    moveStack                         = false,
    showStatusMessagesInConsole       = true,
    showEventMessagesInConsole        = true,
    showInfoMessagesInConsole         = true,
    showTimestampsInConsole           = true,
    showLevelsInConsole               = true,
    openPrivateMessageTabs            = false,
    -- The answers of NPCs in the NPCs tab (on) or in Local Chat (off). See game_console.
    npcChatTab                        = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            if modules.game_console and modules.game_console.updateNpcChat then
                modules.game_console.updateNpcChat(value)
            end
        end
    },
    -- On by default (see the one-time flip in options.lua setup). On, the log
    -- keeps only the status lines that name the player or address them
    -- directly, which drops every "<someone else> loses N hitpoints due to an
    -- attack by ..." a bystander would otherwise read. Off shows them all.
    -- Applied in game_textmessage.
    --
    -- Replaces showOthersStatusMessagesInConsole, which was wired to a
    -- MessageSettings entry no message mode ever mapped to, so the checkbox in
    -- the Interface options did nothing at all.
    hideOthersServerLogMessages       = true,
    showPrivateMessagesOnScreen       = true,
    -- Off by default, since on-screen loot was once switched off for everyone.
    -- A new key, not showLootMessagesOnScreen: the load loop writes every
    -- option back, so every existing config holds that one as true from when
    -- its checkbox did nothing, and reusing it would turn loot on for them all.
    showLootOnScreen                  = false,
    showHighlightedUnderline          = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            local settings = g_settings.getNode('game_console') or {}
            settings.showHighlightedUnderline = value
            g_settings.setNode('game_console', settings)
            if modules and modules.game_console and modules.game_console.setShowHighlightedUnderline then
                modules.game_console.setShowHighlightedUnderline(value)
            end
        end
    },
    showOutfitsOnList                 = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            CharacterList.updateCharactersAppearances(value)
        end
    },
    openMaximized                     = false,
    backgroundFrameRate               = {
        value = 501,
        action = function(value, options, controller, panels, extraWidgets)
            local text, v = value, value
            if value <= 0 or value >= 501 then
                text = 'max'
                v = 0
            end

            panels.graphicsPanel:recursiveGetChildById('backgroundFrameRate'):setText(tr('Game framerate limit: %s', text))
            g_app.setMaxFps(v)
        end
    },
    -- Audio is disabled entirely on this client by request: these three
    -- default to off/silent and force the engine off regardless of what a
    -- previously-saved setting or the (still present) options-panel controls
    -- ask for. The topbar mute button is gone too -- see options.lua.
    enableAudio                       = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            if g_sounds then
                g_sounds.setAudioEnabled(false)
            end
        end
    },
    enableMusicSound                  = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            if g_sounds then
                g_sounds.getChannel(SoundChannels.Music):setEnabled(false)
            end
        end
    },
    musicSoundVolume                  = {
        value = 0,
        action = function(value, options, controller, panels, extraWidgets)
            if g_sounds then
                g_sounds.getChannel(SoundChannels.Music):setGain(0)
            end
            panels.soundPanel:recursiveGetChildById('musicSoundVolume'):setText(tr('Music volume: %d', 0))
        end
    },
    enableLights                      = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            panels.gameMapPanel:setDrawLights(value and options.ambientLight.value < 100)
            -- The ambientLight slider this used to enable/disable no longer
            -- exists in styles/graphics/effects.otui; the lookup would be nil.
        end
    },
    -- Health, minimap and the main options panel, in percent; 60 is the style's
    -- own opacity. The equipment has its own slider below. setOption only stores
    -- option.value after the action, so the opacity is worked out from value
    -- here rather than through getSidePanelOpacity.
    sidePanelOpacity                  = {
        -- 100 in the classic look: no see-through panels as standard (Mike, 17 Dec 2026);
        -- 60 in oak, as all three panel sliders (Mike, 18 Dec 2026).
        value = g_settings.getBoolean('classicLook') and 100 or 60,
        action = function(value, options, controller, panels, extraWidgets)
            local backgrounds = g_ui.getRootWidget():recursiveGetChildrenByStyleName('PhantomMiniWindowBackground')
            for _, background in ipairs(backgrounds) do
                if not background.equipmentBackground then
                    background:setOpacity(value / 100)
                end
            end
            setSliderText(panels, 'sidePanelOpacity', tr('Side panel opacity: %d%%', value))
        end
    },
    sidePanelWindowOpacity            = {
        value = g_settings.getBoolean('classicLook') and 100 or 60,
        action = function(value, options, controller, panels, extraWidgets)
            UIMiniWindow.setAllFramesOpacity(value)
            setSliderText(panels, 'sidePanelWindowOpacity', tr('Side panel window opacity: %d%%', value))
        end
    },
    -- TSR (Dec 2026): the equipment panel, in percent: its window background
    -- (game_inventory) and the inside of the 10 slots (EquipmentSlotFill,
    -- data/styles/10-items.otui). 0 is the see-through look; the items, the
    -- empty-slot pictures and the rarity frames are drawn over it at full strength.
    equipmentOpacity                  = {
        value = g_settings.getBoolean('classicLook') and 100 or 60,
        action = function(value, options, controller, panels, extraWidgets)
            local root = g_ui.getRootWidget()
            for _, fill in ipairs(root:recursiveGetChildrenByStyleName('EquipmentSlotFill')) do
                fill:setOpacity(value / 100)
            end
            for _, background in ipairs(root:recursiveGetChildrenByStyleName('PhantomMiniWindowBackground')) do
                if background.equipmentBackground then
                    background:setOpacity(value / 100)
                end
            end
            setSliderText(panels, 'equipmentOpacity', tr('Equipment opacity: %d%%', value))
        end
    },
    limitVisibleDimension             = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            panels.gameMapPanel:setLimitVisibleDimension(value)
        end
    },
    floatingEffect                    = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            g_map.setFloatingEffect(value)
        end
    },
    -- Minimum brightness: no tile is drawn darker than this, however dark the
    -- world light is. Caves get no world light at all (MapView::updateLight
    -- gives every floor below the sea floor an empty Light), so at 0% an unlit
    -- cave is pitch black. Existing configs were pinned to 0 and are moved to
    -- the default once in options.lua.
    ambientLight                      = {
        value = 30,
        action = function(value, options, controller, panels, extraWidgets)
            panels.gameMapPanel:setMinimumAmbientLight(value / 100)
            panels.gameMapPanel:setDrawLights(options.enableLights.value and value < 100)
            local slider = panels.graphicsEffectsPanel and panels.graphicsEffectsPanel:recursiveGetChildById('ambientLight')
            if slider then
                slider:setText(tr('Minimum brightness: %d%%', value))
            end
        end
    },
    displayNames                      = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            panels.gameMapPanel:setDrawNames(value)

            if g_gameConfig.isDrawingInformationByWidget() then
                modules.game_creatureinformation.toggleInformation()
            end
        end
    },
    displayHealth                     = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            panels.gameMapPanel:setDrawHealthBars(value)

            if g_gameConfig.isDrawingInformationByWidget() then
                modules.game_creatureinformation.toggleInformation()
            end
        end
    },
    displayMana                       = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            panels.gameMapPanel:setDrawManaBar(value)

            if g_gameConfig.isDrawingInformationByWidget() then
                modules.game_creatureinformation.toggleInformation()
            end
        end
    },
    -- Off hides the title above every other player's name except [ADMIN]; the
    -- player's own stays. Applied in game_titles.
    showPlayerTitles                  = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            if modules.game_titles and modules.game_titles.setShowOthers then
                modules.game_titles.setShowOthers(value)
            end
        end
    },
    displayHarmony                     = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            panels.gameMapPanel:setDrawHarmony(value)
        end
    },
    displayText                       = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            g_app.setDrawTexts(value)
        end
    },
    crosshair                         = {
        value = 'default',
        action = function(value, options, controller, panels, extraWidgets)
            local texture = value ~= 'disabled' and options.mouseSelectionGraphics.value and
                '/images/game/crosshair/' .. value

            panels.gameMapPanel:setCrosshairTexture(texture or nil)
            panels.interface:recursiveGetChildById('crosshair'):setCurrentOptionByData(value, true)
        end
    },
    nativeCursor = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            if value then
                -- Disable animated cursor when native cursor is enabled
                if options.showAnimatedCursor.value then
                    options.showAnimatedCursor.value = false
                    g_settings.set('showAnimatedCursor', false)
                    panels.gameMapPanel:setCursorAnimations(false)
                    -- Update the UI checkbox
                    local widget = panels.interface:recursiveGetChildById('showAnimatedCursor')
                    if widget then
                        widget:setChecked(false)
                    end
                end
                -- Set native cursor mode flag
                g_mouse.setUseNativeCursor(true)
                -- Push cursor to mark as changed (prevents game from overriding)
                g_mouse.pushCursor('window')
                -- Then restore to native Windows cursor
                g_window.restoreMouseCursor()
            else
                g_mouse.setUseNativeCursor(false)
                g_mouse.popCursor('window')
            end
        end
    },
    enableHighlightMouseTarget        = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            panels.gameMapPanel:setDrawHighlightTarget(value and options.mouseSelectionGraphics.value)
        end
    },
    -- Master switch over both mouse-over decorations: the crosshair square the
    -- map draws on the tile under the cursor and the yellow pulse on the thing
    -- it holds. Off wins over the two Interface-panel controls, which read this
    -- option back, so it commits its own value before delegating -- setOption
    -- only writes option.value after the action returns. setup() applies the
    -- options in an undefined order, which is why all three re-apply the
    -- others' current state rather than only their own.
    mouseSelectionGraphics            = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            options.mouseSelectionGraphics.value = value
            options.crosshair.action(options.crosshair.value, options, controller, panels, extraWidgets)
            options.enableHighlightMouseTarget.action(options.enableHighlightMouseTarget.value, options, controller,
                panels, extraWidgets)
        end
    },
    showAnimatedCursor = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            if value then
                -- Disable native cursor when animated cursor is enabled
                if options.nativeCursor.value then
                    options.nativeCursor.value = false
                    g_settings.set('nativeCursor', false)
                    -- Before the pop, and not only on the checkbox: popCursor
                    -- and refreshCursor both hand the cursor straight back to
                    -- the OS while this flag is set, so leaving it true here
                    -- pinned the native cursor with animations supposedly on.
                    g_mouse.setUseNativeCursor(false)
                    g_mouse.popCursor('window')
                    -- Update the UI checkbox
                    local widget = panels.interface:recursiveGetChildById('nativeCursor')
                    if widget then
                        widget:setChecked(false)
                    end
                end
            end
            panels.gameMapPanel:setCursorAnimations(value)
        end
    },
    showDragIcon        = {
        value = true,
    },
    shiftClickOpensNewWindow          = true,
    shiftClickOpensFixedContainers    = false,
    shiftRightClickOpensNewWindow     = false,
    contextMenuCreateMark             = true,
    -- Read by game_signhover every time it looks at the mouse.
    showSignText                      = true,
    showPartyMembersOnMinimap = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            -- Repainted here rather than left to the module's own cycle, so
            -- unticking the box clears the dots while the options window is
            -- still open instead of a quarter second later.
            local tracker = modules.game_partytracker
            if tracker and tracker.refresh then
                tracker.refresh()
            end
        end
    },
    antialiasingMode                  = {
        value = 1,
        action = function(value, options, controller, panels, extraWidgets)
            panels.gameMapPanel:setAntiAliasingMode(value)
            panels.graphicsPanel:recursiveGetChildById('antialiasingMode'):setCurrentOptionByData(value, true)
        end
    },
    shadowFloorIntensity              = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            panels.gameMapPanel:setShadowFloorIntensity(1 - (value / 100))
        end
    },
    optimizeFps                       = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            g_app.optimize(value)
        end
    },
    forceEffectOptimization           = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            g_app.forceEffectOptimization(value)
        end
    },
    -- On by default: magic effects go to DrawOrder::FOURTH instead of THIRD
    -- (src/client/tile.cpp:58), so they composite after everything else on the
    -- floor rather than in tile order. Without it a corpse dropped on -- or
    -- just south-east of -- a tile buries the effect playing there, which hid
    -- the cursed chest spawn warnings exactly when a wave had just died on top
    -- of them.
    drawEffectOnTop                   = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            g_app.setDrawEffectOnTop(value)
        end
    },
    -- Off hides the faint regional-weather map shaders (OTSERV data/world_events/,
    -- "<key>:<strength>" on opcode 76). A GM atmosphere toggle still shows.
    weatherEffects                    = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            if modules.game_shaders then
                modules.game_shaders.setWeatherEffects(value)
            end
        end
    },
    -- Local only. Off takes the rarity glow off items lying on the floor
    -- (opcode 72); game_attachedeffects' wearShine reads it.
    rarityGlow                        = true,
    -- Local only. Off draws every mounted creature on foot: the mount sprite is
    -- skipped and the rider is drawn standing instead of seated. The server is
    -- never told, so mount speed and everything else still apply -- this only
    -- changes what this client renders. Applied per frame, so toggling updates
    -- creatures already on screen without waiting for an outfit change.
    showMounts                        = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            g_app.setDrawMounts(value)
            -- a rider's aura sits higher while the mount is drawn (game_cosmetics)
            if modules.game_cosmetics and modules.game_cosmetics.refresh then
                modules.game_cosmetics.refresh()
            end
        end
    },
    -- Local only. Off draws nobody's aura, this player's own included; what is
    -- owned and worn is untouched, so turning it back on shows them at once.
    -- Applied in game_cosmetics.
    showAuras                         = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            if modules.game_cosmetics and modules.game_cosmetics.setShown then
                modules.game_cosmetics.setShown('showAuras', value)
            end
        end
    },
    -- Local only, like showAuras: off draws nobody's wings, this player's own
    -- included. Applied in game_cosmetics.
    showWings                         = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            if modules.game_cosmetics and modules.game_cosmetics.setShown then
                modules.game_cosmetics.setShown('showWings', value)
            end
        end
    },
    -- Local only, like showAuras: off draws nobody's shader or outline, this
    -- player's own included. Applied in game_cosmetics.
    showShaders                       = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            if modules.game_cosmetics and modules.game_cosmetics.setShown then
                modules.game_cosmetics.setShown('showShaders', value)
            end
        end
    },
    showOutlines                      = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            if modules.game_cosmetics and modules.game_cosmetics.setShown then
                modules.game_cosmetics.setShown('showOutlines', value)
            end
        end
    },
    floorViewMode                     = {
        value = 0,
        action = function(value, options, controller, panels, extraWidgets)
            panels.gameMapPanel:setFloorViewMode(value)
            panels.graphicsEffectsPanel:recursiveGetChildById('floorViewMode'):setCurrentOptionByData(value, true)
            -- The floorFading slider this used to enable only in fade mode no
            -- longer exists in styles/graphics/effects.otui.
        end
    },
    -- No UI any more, same as ambientLight above. Pinned to 500 ms and forced
    -- there on load in options.lua.
    floorFading                       = {
        value = 500,
        action = function(value, options, controller, panels, extraWidgets)
            panels.gameMapPanel:setFloorFading(tonumber(value))
        end
    },
    asyncTxtLoading                   = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            if g_game.isUsingProtobuf() then
                value = true
            elseif g_app.isEncrypted() then
                local asyncWidget = panels.graphicsPanel:recursiveGetChildById('asyncTxtLoading')
                asyncWidget:setEnabled(false)
                asyncWidget:setChecked(false)
                return
            end

            g_app.setLoadingAsyncTexture(value)
        end
    },
    -- The four scale options below have no UI any more: their OptionScaleScroll
    -- rows were removed from styles/interface/HUD.otui, so the setText calls
    -- that dressed those rows are gone with them -- the widgets they looked up
    -- no longer exist and the lookup would return nil.
    --
    -- Both mappings that produced anything other than 1x are also gone. A
    -- stored 1 lands on exactly 1x (1/2 + 0.5), and the `value == 0` branch
    -- that fell back to g_window.getDisplayDensity() is dropped, since that was
    -- the path that made a HiDPI display scale past 1x on a fresh install.
    -- Anything at or below 1 now clamps to 1x, and options.lua's setup() forces
    -- all four to 1 on load regardless of what a previous session saved.
    hudScale                          = {
        event = nil,
        value = 1,
        action = function(value, options, controller, panels, extraWidgets)
            value = value / 2

            if options.hudScale.event ~= nil then
                removeEvent(options.hudScale.event)
            end

            -- Debounce kept: client_topmenu's mobile zoom buttons still drive
            -- this option (topmenu.lua:94) and can fire it rapidly.
            options.hudScale.event = scheduleEvent(function()
                g_app.setHUDScale(math.max(value + 0.5, 1))
                options.hudScale.event = nil
            end, 250)
        end
    },
    creatureInformationScale          = {
        value = 1,
        action = function(value, options, controller, panels, extraWidgets)
            g_app.setCreatureInformationScale(math.max(value / 2 + 0.5, 1))
        end
    },
    staticTextScale                   = {
        value = 1,
        action = function(value, options, controller, panels, extraWidgets)
            g_app.setStaticTextScale(math.max(value / 2 + 0.5, 1))
        end
    },
    animatedTextScale                 = {
        value = 1,
        action = function(value, options, controller, panels, extraWidgets)
            g_app.setAnimatedTextScale(math.max(value / 2 + 0.5, 1))
        end
    },
    showLeftExtraPanel                = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            modules.game_interface.getLeftExtraPanel():setOn(value)
            -- Update action bars when left extra panel visibility changes
            if modules.game_actionbar and modules.game_actionbar.updateVisibleWidgetsExternal then
                addEvent(function()
                    modules.game_actionbar.updateVisibleWidgetsExternal()
                end)
            end
        end
    },
    showLeftPanel                     = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            modules.game_interface.getLeftPanel():setOn(value)
            if modules.client_topmenu and modules.client_topmenu.dockPing then
                modules.client_topmenu.dockPing()
            end
            if modules.game_cooldown and modules.game_cooldown.updateDock then
                modules.game_cooldown.updateDock()
            end
            -- Update action bars when left panel visibility changes
            if modules.game_actionbar and modules.game_actionbar.updateVisibleWidgetsExternal then
                addEvent(function()
                    modules.game_actionbar.updateVisibleWidgetsExternal()
                end)
            end
        end
    },
    showRightExtraPanel               = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            modules.game_interface.getRightExtraPanel():setOn(value)
            -- Update action bars when right extra panel visibility changes
            if modules.game_actionbar and modules.game_actionbar.updateVisibleWidgetsExternal then
                addEvent(function()
                    modules.game_actionbar.updateVisibleWidgetsExternal()
                end)
            end
        end
    },
    showSpellCooldowns                = {
        value = true,
        action = function(value, options, controller, panels, extraWidgets)
            modules.game_cooldown.setSpellCooldownsVisible(value)
        end
    },
    dontStretchShrink                 = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            addEvent(function()
                modules.game_interface.updateStretchShrink()
            end)
        end
    },
    setEffectAlphaScroll              = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            g_client.setEffectAlpha(value / 100)
            panels.graphicsEffectsPanel:recursiveGetChildById('setEffectAlphaScroll'):setText(tr('Opacity Effect: %s%%',
                value))
        end
    },
    setMissileAlphaScroll             = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            g_client.setMissileAlpha(value / 100)
            panels.graphicsEffectsPanel:recursiveGetChildById('setMissileAlphaScroll'):setText(tr(
                'Opacity Missile: %s%%', value))
        end
    },
    distFromCenScrollbar              = {
        value = 0,
        action = function(value, options, controller, panels, extraWidgets)
            local bar = modules.game_healthcircle.optionPanel:recursiveGetChildById('distFromCenScrollbar')
            bar:setText(tr('Distance: %s', bar:recursiveGetChildById('valueBar'):getValue()))
            modules.game_healthcircle.setDistanceFromCenter(bar:recursiveGetChildById('valueBar'):getValue())
        end
    },
    opacityScrollbar                  = {
        value = 0,
        action = function(value, options, controller, panels, extraWidgets)
            local bar = modules.game_healthcircle.optionPanel:recursiveGetChildById('opacityScrollbar')
            bar:setText(tr('Opacity: %s', bar:recursiveGetChildById('valueBar'):getValue() / 100))
            modules.game_healthcircle.setCircleOpacity(bar:recursiveGetChildById('valueBar'):getValue() / 100)
        end
    },
    profile                           = {
        value = 1,
    },
    rightJoystick                     = {
        value = false,
        action = function(value, options, controller, panels, extraWidgets)
            if not g_platform.isMobile() then return end
            if value == true then
                modules.game_shortcuts.getPanel():breakAnchors()
                modules.game_shortcuts.getPanel():addAnchor(AnchorBottom, "parent", AnchorBottom)
                modules.game_shortcuts.getPanel():addAnchor(AnchorLeft, "parent", AnchorLeft)

                modules.game_joystick.getPanel():breakAnchors()
                modules.game_joystick.getPanel():addAnchor(AnchorBottom, "parent", AnchorBottom)
                modules.game_joystick.getPanel():addAnchor(AnchorRight, "parent", AnchorRight)
            else
                modules.game_joystick.getPanel():breakAnchors()
                modules.game_joystick.getPanel():addAnchor(AnchorBottom, "parent", AnchorBottom)
                modules.game_joystick.getPanel():addAnchor(AnchorLeft, "parent", AnchorLeft)

                modules.game_shortcuts.getPanel():breakAnchors()
                modules.game_shortcuts.getPanel():addAnchor(AnchorBottom, "parent", AnchorBottom)
                modules.game_shortcuts.getPanel():addAnchor(AnchorRight, "parent", AnchorRight)
            end
        end
    },
    showExpiryInInvetory              = {
        value = true,
        event = nil,
        action = function(value, options, controller, panels, extraWidgets)
            if options.showExpiryInContainers.event ~= nil then
                removeEvent(options.showExpiryInInvetory.event)
            end
            options.showExpiryInInvetory.event = scheduleEvent(function()
                modules.game_inventory.reloadInventory()
                options.showExpiryInInvetory.event = nil
            end, 100)
        end
    },
    showExpiryInContainers            = {
        value = true,
        event = nil,
        action = function(value, options, controller, panels, extraWidgets)
            if options.showExpiryInContainers.event ~= nil then
                removeEvent(options.showExpiryInContainers.event)
            end
            options.showExpiryInContainers.event = scheduleEvent(function()
                modules.game_containers.reloadContainers()
                options.showExpiryInContainers.event = nil
            end, 100)
        end
    },
    showExpiryOnUnusedItems           = true,
    framesRarity                      = {
        value = 'frames',
        event = nil,
        action = function(value, options, controller, panels, extraWidgets)
            local newValue = value
            if newValue == 'None' then
                newValue = nil
            end
            -- The box is on the Colors page (modules/game_colors), which
            -- follows the option and repaints the containers and the
            -- equipment slots itself. Before it has loaded, reload the
            -- containers as before.
            local colors = modules.game_colors
            if colors and colors.onFramesOption then
                colors.onFramesOption(newValue)
                return
            end
            if options.framesRarity.event ~= nil then
                removeEvent(options.framesRarity.event)
            end
            options.framesRarity.event = scheduleEvent(function()
                modules.game_containers.reloadContainers()
                options.framesRarity.event = nil
            end, 100)
        end
    },
    autoSwitchPreset                  = false,
    listKeybindsPanel                 = {
        action = function(value, options, controller, panels, extraWidgets)
            listKeybindsComboBox(value)
        end
    },
    graphicalCooldown = {
        value = true
    },
    cooldownSecond = {
        value = true
    },
    actionBarShowBottom1 = {
        value = true
    },
    actionBarShowBottom2 = {
        value = false
    },
    actionBarShowBottom3 = {
        value = false
    },
    actionBarShowLeft1 = {
        value = false
    },
    actionBarShowLeft2 = {
        value = false
    },
    actionBarShowLeft3 = {
        value = false
    },
    actionBarShowRight1 = {
        value = false
    },
    actionBarShowRight2 = {
        value = false
    },
    actionBarShowRight3 = {
        value = false
    },
    allActionBar46 = {
        value = false
    },
    allActionBar13 = {
        value = true
    },
    allActionBar79 = {
        value = false
    },
    actionTooltip = {
        value = true
    },
    showSpellParameters = {
        value = true
    },
    showHKObjectsBars = {
        value = true
    },
    showAssignedHKButton = {
        value = true
    },
    actionBarBottomLocked = false,
    actionBarLeftLocked = false,
    actionBarRightLocked = false,
    setOwnSpellEffectAlphaScroll = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            panels.graphicsEffectsPanel:recursiveGetChildById('setOwnSpellEffectAlphaScroll'):setText(string.format('Own Spells Effect: %s %%',
                value))
            g_client.setOwnSpellEffectAlpha(value / 100)
        end
    },
    setOtherPlayerSpellEffectAlphaScroll = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            panels.graphicsEffectsPanel:recursiveGetChildById('setOtherPlayerSpellEffectAlphaScroll'):setText(string.format('Other Player Spells Effect: %s %%',
                value))
           g_client.setOtherPlayerSpellEffectAlpha(value / 100)
        end
    },
    setCreatureSpellEffectAlphaScroll = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            panels.graphicsEffectsPanel:recursiveGetChildById('setCreatureSpellEffectAlphaScroll'):setText(string.format('Creature Spells Effect: %s %%',
                value))
            g_client.setCreatureSpellEffectAlpha(value / 100)
        end
    },
    setBossAreaCreatureEffectAlphaScroll = {
        value = 100,
        action = function(value, options, controller, panels, extraWidgets)
            panels.graphicsEffectsPanel:recursiveGetChildById('setBossAreaCreatureEffectAlphaScroll'):setText(string.format('Boss Area Creature Effect: %s %%',
                value))
           g_client.setBossAreaCreatureEffectAlpha(value / 100)
        end
    },
    showInfoBanner = true,
}
