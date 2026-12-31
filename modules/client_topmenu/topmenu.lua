-- private variables
local topMenu
local rightButtonsPanel
local leftButtonsPanel
local rightGameButtonsPanel
local topLeftTogglesPanel
local topLeftButtonsPanel
local topLeftOnlinePlayersLabel

local topLeftDiscordStreamersLabel
local topLeftYoutubeViewersLabel
local topLeftYoutubeStreamersLabel
local fpsLabel
local pingLabel
local topLeftYoutubeLink
local topLeftDiscordLink
local loginBar
local loginFpsPill
local loginFpsLabel
local loginPlayersLabel
local loginDiscordButton
local loginYoutubeButton
local url_discord = ""
local url_youtube = ""
local DEFAULT_DISCORD_URL = "https://discord.com/invite/theshatteredrealms"
local DEFAULT_YOUTUBE_URL = "https://shatteredrealms.net" -- the homepage until there is a YouTube channel
local lastSyncValue = -1
local fpsEvent = nil
local fpsMin = -1;
local fpsMax = -1;
local pingPanel
local pingRow
local fpsRow
local fpsPanel2
local PingWidget
local pingImg

local zoomInButton = nil
local zoomOutButton = nil
local zoomLevel = 2

local managerAccountsButton = nil
-- private functions
local function addButton(id, description, icon, callback, panel, toggle, front)
    local class
    if toggle then
        class = 'MainToggleButton'
    else
        class = 'Button'
    end

    local button = panel:getChildById(id)
    if not button then
        button = g_ui.createWidget(class)
        if front then
            panel:insertChild(1, button)
        else
            panel:addChild(button)
        end
    end
    button:setId(id)
    button:setTooltip(description)
    local iconPath = toggle and resolvepath(icon, 3) or nil
    if toggle then
        button:setIcon(iconPath)
    else
        button:setText(description)
    end
    button.onMouseRelease = function(widget, mousePos, mouseButton)
        if widget:containsPoint(mousePos) and mouseButton ~= MouseMidButton then
            callback()
            return true
        end
    end

    -- Same record game_mainpanel.createButton leaves behind, so game_widgets can
    -- mirror a top-bar button without caring which of the two paths made it. Only
    -- toggles carry it: a plain Button is a label, not a widget icon.
    if toggle then
        button.widgetMirror = {
            tooltip = description,
            icon = iconPath,
            callback = callback
        }
    end

    return button
end

local function updateZoomButtons()
    if zoomInButton then
        zoomInButton:setEnabled(zoomLevel < 6)
    end
    if zoomOutButton then
        zoomOutButton:setEnabled(zoomLevel > 1.5)
    end
end

local function setZoom(value)
    local oldValue = zoomLevel
    zoomLevel = math.max(1.5, math.min(6, value))
    modules.client_options.setOption('hudScale', zoomLevel)
    updateZoomButtons()
    return oldValue ~= zoomLevel
end

-- public functions
function init()
    connect(g_game, {
        onGameStart = online,
        onGameEnd = offline,
        onPingBack = updatePing
    })
    connect(g_app, {
        onFps = updateFps
    })

    topMenu = g_ui.displayUI('topmenu')

    topLeftButtonsPanel = topMenu:getChildById('topLeftButtonsPanel')
    topLeftTogglesPanel = topMenu:getChildById('topLeftTogglesPanel')
    rightButtonsPanel = topMenu:getChildById('rightButtonsPanel')
    leftButtonsPanel = topMenu:getChildById('leftButtonsPanel')
    rightGameButtonsPanel = topMenu:getChildById('rightGameButtonsPanel')
    pingLabel = topMenu:getChildById('pingLabel')
    fpsLabel = topMenu:getChildById('fpsLabel')

    topLeftOnlinePlayersLabel = topMenu:recursiveGetChildById('topLeftOnlinePlayersLabel')

    topLeftDiscordStreamersLabel = topMenu:recursiveGetChildById('topLeftDiscordStreamersLabel')
    topLeftYoutubeViewersLabel = topMenu:recursiveGetChildById('topLeftYoutubeViewersLabel')
    topLeftYoutubeStreamersLabel = topMenu:recursiveGetChildById('topLeftYoutubeStreamersLabel')

    topLeftYoutubeLink = topMenu:recursiveGetChildById('youtubeIcon')
    topLeftDiscordLink = topMenu:recursiveGetChildById('discordIcon')

    -- The login screen's own chrome; the old bar above stays for Ctrl+Shift+T in game.
    loginBar = g_ui.displayUI('loginbar')
    loginFpsPill = loginBar:recursiveGetChildById('fpsPill')
    loginFpsLabel = loginBar:recursiveGetChildById('fpsPillLabel')
    loginPlayersLabel = loginBar:recursiveGetChildById('playersPillLabel')
    loginDiscordButton = loginBar:recursiveGetChildById('discordButton')
    loginYoutubeButton = loginBar:recursiveGetChildById('youtubeButton')
    topMenu:hide()

    Keybind.new("UI", "Toggle Top Menu", "Ctrl+Shift+T", "")
    Keybind.bind("UI", "Toggle Top Menu", {
      {
        type = KEY_DOWN,
        callback = toggle,
      }
    })
    if Services.websites and not managerAccountsButton then
        managerAccountsButton = modules.client_topmenu.addTopRightRegularButton('hotkeysButton', tr('Manage Account'),
            nil, openManagerAccounts)
    end
    if g_platform.isMobile() then
        zoomInButton = modules.client_topmenu.addLeftToggleButton('zoomInButton', 'Zoom In',
            '/images/topbuttons/zoomin', function()
                setZoom(zoomLevel + 0.5)
            end)

        zoomOutButton = modules.client_topmenu.addLeftToggleButton('zoomOutButton', 'Zoom Out',
            '/images/topbuttons/zoomout', function()
                setZoom(zoomLevel - 0.5)
            end)
        updateZoomButtons()
    end
    -- login.php sends no links today, so these defaults are what the buttons open.
    setLinkDiscord(nil)
    setLinkYoutube(nil)
    if g_game.isOnline() then
        online()
    end
end

function terminate()
    disconnect(g_game, {
        onGameStart = online,
        onGameEnd = offline,
        onPingBack = updatePing
    })
    disconnect(g_app, {
        onFps = updateFps
    })

    topMenu:destroy()
    loginBar:destroy()
    loginBar = nil
    if PingWidget and not PingWidget:isDestroyed() then
        PingWidget:destroy()
        PingWidget = nil
        pingRow = nil
        pingPanel = nil
        pingImg = nil
        fpsRow = nil
        fpsPanel2 = nil
    end
    if managerAccountsButton and not managerAccountsButton:isDestroyed() then
        managerAccountsButton:destroy()
        managerAccountsButton = nil
    end
    if g_platform.isMobile() then
        if zoomInButton and not zoomOutButton:isDestroyed() then
            zoomInButton:destroy()
            zoomInButton= nil
        end
        if zoomOutButton and not zoomOutButton:isDestroyed() then
            zoomOutButton:destroy()
            zoomOutButton= nil
        end
    end

    Keybind.delete("UI", "Toggle Top Menu")
end

function hide()
    topMenu:hide()

    -- Reclaim the bar's 32px. A hidden widget keeps its rect in this engine, so
    -- gameRootPanel's anchor to topMenu.bottom (gameinterface.otui:60) would
    -- leave an empty band across the top rather than free space.
    --
    -- The map grows into it. The tile count is pinned at 29x15 by
    -- enforceExtendedView, so the same tiles are drawn into a taller box and
    -- each one renders slightly larger -- nothing enters or leaves the view.
    --
    -- No-op in view modes 0 and 1: extendedView(false) already puts the root
    -- panel at parent.top.
    modules.game_interface.getRootPanel():addAnchor(AnchorTop, 'parent', AnchorTop)
end

function show()
    topMenu:show()
    topMenu:raise()
    topMenu:focus()
    if modules.game_interface.currentViewMode >= 2 then
        modules.game_interface.getRootPanel():addAnchor(AnchorTop, 'topMenu', AnchorBottom)
    end
end

function online()
    showGameButtons()
    loginBar:hide()

    addEvent(function()
        if modules.game_interface.currentViewMode < 2 and g_game.isOnline() then
            hide()
        end
        local showPing = modules.client_options.getOption('showPing')
        local pingFeatureAvailable = g_game.getFeature(GameClientPing) or g_game.getFeature(GameExtendedClientPing)
        
        if not PingWidget then
            PingWidget = g_ui.loadUI("pingFps", modules.game_interface.getMapPanel())

            fpsRow = PingWidget and PingWidget:getChildById('fpsRow')
            fpsPanel2 = fpsRow and fpsRow:getChildById('text')

            pingRow = PingWidget and PingWidget:getChildById('pingRow')
            pingPanel = pingRow and pingRow:getChildById('text')
            pingImg = pingRow and pingRow:getChildById('icon')

            -- A widget that failed to build reads exactly like an option that
            -- is switched off, so say which piece is missing rather than
            -- leaving a blank corner.
            if not (fpsRow and fpsPanel2 and pingRow and pingPanel and pingImg) then
                g_logger.error(string.format(
                    'pingFps.otui did not build: fpsRow=%s fpsText=%s pingRow=%s pingText=%s pingIcon=%s',
                    tostring(fpsRow ~= nil), tostring(fpsPanel2 ~= nil), tostring(pingRow ~= nil),
                    tostring(pingPanel ~= nil), tostring(pingImg ~= nil)))
            end
        end

        if not pingRow then
            return
        end
        dockPing()

        -- The rows sit in a verticalBox that skips invisible children, so
        -- hiding the fps row is what pulls the ping line up into its place
        -- rather than leaving a hole above it.
        pingLabel:setVisible(showPing and pingFeatureAvailable)
        pingRow:setVisible(showPing and pingFeatureAvailable)

        local showFps = modules.client_options.getOption('showFps')
        fpsRow:setVisible(showFps)
    end)
end

-- "Classic + Gamewindow" keeps the map empty, so the fps and lag lines stand at the top of the
-- left side panel there. Everywhere else, and when that panel is closed, they are on the map.
local pingDock = nil

function dockPing()
    if not PingWidget then
        return
    end
    local interface = modules.game_interface
    local docked = interface.currentViewMode == interface.VIEW_GAMEWINDOW and interface.getLeftPanel():isOn()
    if docked then
        if not pingDock then
            pingDock = g_ui.createWidget('PhantomMiniWindow')
            pingDock:setId('pingDock')
            pingDock:setDraggable(false)
            pingDock:setHeight(42)
            interface.getLeftPanel():insertChild(1, pingDock)
        end
        PingWidget:setParent(pingDock)
    else
        PingWidget:setParent(interface.getMapPanel())
        if pingDock then
            pingDock:destroy()
            pingDock = nil
        end
    end
    PingWidget:addAnchor(AnchorTop, 'parent', AnchorTop)
    PingWidget:addAnchor(AnchorLeft, 'parent', AnchorLeft)
end

function offline()
    hideGameButtons()
    loginBar:show()
    pingLabel:hide()
    if pingRow then
        pingRow:hide()
    end
    fpsMin = -1
end

function updateFps(fps)
    if fpsLabel:isVisible() then -- for the time being retained for the extended view
        local text = 'FPS ' .. fps
        if g_game.isOnline() then
            local vsync = modules.client_options.getOption('vsync')
            if fpsEvent == nil and lastSyncValue ~= vsync then
                fpsEvent = scheduleEvent(function()
                    fpsMin = -1
                    lastSyncValue = vsync
                    fpsEvent = nil
                end, 2000)
            end

            if fpsMin == -1 then
                fpsMin = fps
                fpsMax = fps
            end

            if fps > fpsMax then
                fpsMax = fps
            end

            if fps < fpsMin then
                fpsMin = fps
            end

            local midFps = math.floor((fpsMin + fpsMax) / 2)
            fpsLabel:setTooltip('Min: ' .. fpsMin .. '\nMid: ' .. midFps .. '\nMax: ' .. fpsMax)
        else
            fpsLabel:removeTooltip()
        end
        fpsLabel:setText(text)
    end

    if loginFpsPill:isVisible() and loginBar:isVisible() then
        loginFpsLabel:setText('FPS: ' .. fps)
    end

    local text = fps .. ' fps'
    if fpsPanel2 and fpsPanel2:isVisible() then
        if g_game.isOnline() then
            fpsPanel2:setText(text)
        end
    end

end

function updatePing(ping)
    if pingLabel:isVisible() then -- for the time being retained for the extended view

        local text = 'Ping: '
        local color
        if ping < 0 then
            text = text .. '??'
            color = 'yellow'
        else
            text = text .. ping .. ' ms'
            if ping >= 500 then
                color = 'red'
            elseif ping >= 250 then
                color = 'yellow'
            else
                color = 'green'
            end
        end
        pingLabel:setColor(color)
        pingLabel:setText(text)
    end
    if pingPanel and pingPanel:isVisible() then

        local text
        local imagen
        if ping < 0 then
            text = 'High lag (??)'
            imagen = '/images/ui/high_ping'
        elseif ping >= 500 then
            text = 'High lag (' .. ping .. ' ms)'
            imagen = '/images/ui/high_ping'
        elseif ping >= 250 then
            text = 'Medium lag (' .. ping .. ' ms)'
            imagen = '/images/ui/medium_ping'
        else
            text = 'Low lag (' .. ping .. ' ms)'
            imagen = '/images/ui/low_ping'
        end

        if pingImg then
            pingImg:setImageSource(imagen)
        end
        pingPanel:setText(text)
    end
end

function setPingVisible(enable)
    pingLabel:setVisible(enable)
    if pingRow then
        pingRow:setVisible(enable)
    end
end

function setFpsVisible(enable)
    fpsLabel:setVisible(enable)
    loginFpsPill:setVisible(enable)
    if fpsRow then
        fpsRow:setVisible(enable)
    end
end

function setPlayersOnline(value)
    local text = value .. " " .. tr('players online')
    topLeftOnlinePlayersLabel:setText(text)
    loginPlayersLabel:setText(text)
end
function setDiscordStreams(value)
    topLeftDiscordStreamersLabel:setText(value)
end

function setYoutubeStreams(value)
    topLeftYoutubeStreamersLabel:setText(value)
end
function setYoutubeViewers(value)
    topLeftYoutubeViewersLabel:setText(value)
end

local function linkOrDefault(value, default)
    if type(value) == 'string' and value ~= '' then
        return value
    end
    return default
end

function setLinkYoutube(value)
    url_youtube = linkOrDefault(value, DEFAULT_YOUTUBE_URL)
    local onClick = function()
        if url_youtube ~= '' then
            g_platform.openUrl(url_youtube)
        end
    end
    topLeftYoutubeLink.onClick = onClick
    loginYoutubeButton.onClick = onClick
end

function setLinkDiscord(value)
    url_discord = linkOrDefault(value, DEFAULT_DISCORD_URL)
    local onClick = function()
        if url_discord ~= '' then
            g_platform.openUrl(url_discord)
        end
    end
    topLeftDiscordLink.onClick = onClick
    loginDiscordButton.onClick = onClick
end

function addLeftButton(id, description, icon, callback, front)
    return addButton(id, description, icon, callback, leftButtonsPanel, false, front)
end

function addLeftToggleButton(id, description, icon, callback, front)
    return addButton(id, description, icon, callback, leftButtonsPanel, true, front)
end

function addRightButton(id, description, icon, callback, front)
    return addButton(id, description, icon, callback, topLeftTogglesPanel, false, front)
end

function addRightToggleButton(id, description, icon, callback, front)
    return addButton(id, description, icon, callback, rightButtonsPanel, true, front)
end

function addLeftGameButton(id, description, icon, callback, front, index)
    if not g_modules.getModule("game_mainpanel"):isLoaded() then
        -- Temp fix. game_mainpanel is not loaded if called from a client_XXX.
        scheduleEvent(function()
            return modules.game_mainpanel.addSpecialToggleButton(id, description, icon, callback, front, index)
        end, 100)
    else
        return modules.game_mainpanel.addSpecialToggleButton(id, description, icon, callback, front, index)

    end
end

function addLeftGameToggleButton(id, description, icon, callback, front, index)
    if not g_modules.getModule("game_mainpanel"):isLoaded() then
        -- Temp fix. game_mainpanel is not loaded if called from a client_XXX.
        scheduleEvent(function()
            return modules.game_mainpanel.addSpecialToggleButton(id, description, icon, callback, front, index)
        end, 100)
    else
        return modules.game_mainpanel.addSpecialToggleButton(id, description, icon, callback, front, index)

    end
end

function addRightGameButton(id, description, icon, callback, front, index)
    if not g_modules.getModule("game_mainpanel"):isLoaded() then
        -- Temp fix. game_mainpanel is not loaded if called from a client_XXX.
        scheduleEvent(function()
            return modules.game_mainpanel.addToggleButton(id, description, icon, callback, front, index)
        end, 100)
    else
        return modules.game_mainpanel.addToggleButton(id, description, icon, callback, front, index)

    end
end

function addRightGameToggleButton(id, description, icon, callback, front, index)
    if not g_modules.getModule("game_mainpanel"):isLoaded() then
        -- Temp fix. game_mainpanel is not loaded if called from a client_XXX.
        scheduleEvent(function()
            return modules.game_mainpanel.addToggleButton(id, description, icon, callback, front, index)
        end, 100)
    else
        return modules.game_mainpanel.addToggleButton(id, description, icon, callback, front, index)

    end

end

function addTopRightRegularButton(id, description, icon, callback, front)
    return addButton(id, description, icon, callback, topLeftButtonsPanel, false, front)
end

function addTopRightToggleButton(id, description, icon, callback, front)
    return addButton(id, description, icon, callback, topLeftTogglesPanel, true, front)
end

function showGameButtons()

    rightGameButtonsPanel:show()
end

function hideGameButtons()

    rightGameButtonsPanel:hide()
end

function getButton(id)
    return topMenu:recursiveGetChildById(id)
end

function getTopMenu()
    return topMenu
end

function getRightGameButtonsPanel()
    return topLeftTogglesPanel
end

function toggle()
    -- The login screen has loginBar instead; the old bar would sit over it.
    if not topMenu or not g_game.isOnline() then
        return
    end

    if topMenu:isVisible() then
        hide()
    else
        show()
    end
end

function openManagerAccounts()
    if Services.websites then
        g_platform.openUrl(Services.websites)
    end

end

function extendedView(extendedView)
    if not topMenu then
        return
    end
    topMenu:breakAnchors()
    if extendedView then
        topMenu:addAnchor(AnchorLeft, 'parent', AnchorLeft)
        topMenu:addAnchor(AnchorRight, 'parent', AnchorRight)

        -- Off in game, where it used to be shown. Everything it carried is
        -- still reachable: its toggles are mirrored in the Widgets window
        -- (game_widgets sweeps this very panel, and isExplicitlyVisible means a
        -- button hidden only because this bar is hidden still gets a mirror),
        -- and ping/fps draw over the map in extended view -- the two setVisible
        -- calls just below take them off the bar, and online() builds
        -- PingWidget on the map panel instead. Ctrl+Shift+T brings the bar back
        -- whenever it is wanted; hide() reclaims its 32px for the map.
        hide()

        pingLabel:setVisible(false)
        fpsLabel:setVisible(false)
        topMenu.topLeftOnlinePlayers:hide()
        topMenu.topLeftDiscord:setWidth(0)
        topMenu.topLeftYoutube:setWidth(0)
        topMenu.topLeftDiscord:hide()
        topMenu.topLeftYoutube:hide()
    else
        -- Hidden in game and on the login screen alike, which has loginBar.
        topMenu:hide()
        topMenu:addAnchor(AnchorHorizontalCenter, 'parent', AnchorHorizontalCenter)
        modules.game_interface.getRootPanel():addAnchor(AnchorTop, 'parent', AnchorTop)
        topMenu:setWidth(1020)
        topMenu.topLeftDiscord:setWidth(110)
        topMenu.topLeftYoutube:setWidth(100)
        topMenu.topLeftOnlinePlayers:show()
        topMenu.topLeftDiscord:show()
        topMenu.topLeftYoutube:show()
    end
end
