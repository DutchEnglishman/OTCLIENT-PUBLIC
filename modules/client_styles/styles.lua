local resourceLoaders = {
    ["otui"] = g_ui.importStyle,
    ["otfont"] = g_fonts.importFont,
    ["ttf"] = g_fonts.importFont,
    ["otf"] = g_fonts.importFont,
    ["otps"] = g_particles.importParticle,
}

function init()
    local device = g_platform.getDevice()
    importResources("styles", "otui", device)

    -- Fonts, particles and cursors make textures, and a module reload (the live
    -- Classic look switch, game_colors) runs off the render thread, where loading
    -- a particle crashed the client in the graphics driver (17 Dec 2026). They are
    -- the same in every skin, so they load once, at start; a reload only imports
    -- the styles again. The flag lives in the real global table, which a reload
    -- of this sandboxed module does not reset.
    if _G.TSR_STYLES_RESOURCES_LOADED then
        return
    end
    _G.TSR_STYLES_RESOURCES_LOADED = true

    importResources("fonts/otfont", "otfont", device)
    importResources("fonts//ttf", "ttf", device)
    importResources("fonts/ttf", "otf", device)
    importResources("particles", "otps", device)

    g_mouse.loadCursors('/cursors/cursors')
    g_gameConfig.loadFonts()
end

function terminate()
end

function importResources(dir, type, device)
    local path = '/' .. dir .. '/'
    local files = g_resources.listDirectoryFiles(path, true, false, true)
    for _, file in pairs(files) do
        if g_resources.isFileType(file, type) then
            resourceLoaders[type](file)
        end
    end

    -- try load device specific resources
    if device then
        local devicePath = g_platform.getDeviceShortName(device.type)
        if devicePath ~= "" then
            table.insertall(files, importResources(dir .. '/' .. devicePath, type))
        end
        local osPath = g_platform.getOsShortName(device.os)
        if osPath ~= "" then
            table.insertall(files, importResources(dir .. '/' .. osPath, type))
        end
        return
    end
    return files
end

function reloadParticles()
    g_particles.terminate()
    local device = g_platform.getDevice()
    importResources("particles", "otps", device)
end
