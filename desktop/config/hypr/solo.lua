-------------------------
---- SOLO WINDOWS -------
-------------------------
-- A window alone on its workspace has no border, but only while the laptop has no external
-- monitor: on the laptop panel a lone window is obviously the focused one, so the
-- session-coloured border (accent.lua) is just a frame. With a monitor plugged in, the border
-- shows which screen has focus, so it stays.
--
-- "Alone" is Hyprland's w[tv1] workspace selector: one tiled, visible window (floating windows
-- don't count, and keep their border). See https://wiki.hypr.land/Configuring/Basics/Workspace-Rules/

local solo = hl.window_rule({
    name        = "solo-no-border",
    match       = { float = false, workspace = "w[tv1]" },
    border_size = 0,
})

local external_connected = require("monitors").external_connected

local function update()
    local on = not external_connected()
    if solo:is_enabled() ~= on then
        solo:set_enabled(on)
        hl.exec_scheduled_prop_refresh_immediately()   -- re-apply rules to the windows already open
    end
end

update()
hl.on("monitor.added", update)
hl.on("monitor.removed", update)
