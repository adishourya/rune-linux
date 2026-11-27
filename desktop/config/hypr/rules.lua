------------------------
---- WINDOW RULES ------
------------------------
-- Carried over from niri (~/.config/niri/config.kdl, glass/startup.kdl), plus Hyprland's
-- own. See https://wiki.hypr.land/Configuring/Basics/Window-Rules/

-- Ignore maximize requests from apps; Super+Shift+F maximizes.
hl.window_rule({
    name  = "suppress-maximize-events",
    match = { class = ".*" },
    suppress_event = "maximize",
})

-- Fix some dragging issues with XWayland.
hl.window_rule({
    name  = "fix-xwayland-drags",
    match = { class = "^$", title = "^$", xwayland = true, float = true, fullscreen = false, pin = false },
    no_focus = true,
})

-- Hyprland's run dialog.
hl.window_rule({
    name  = "move-hyprland-run",
    match = { class = "hyprland-run" },
    move  = "20 monitor_h-120",
    float = true,
})

-- niri: small utilities open floating.
for _, class in ipairs({
    "^org\\.gnome\\.Calculator$", "^gnome-calculator$", "^galculator$",
    "^xdg-desktop-portal.*$", "^zoom$",
}) do
    hl.window_rule({
        name  = "float-" .. class:gsub("[^%w]", ""),
        match = { class = class },
        float = true,
        center = true,
    })
end

-- Luma launcher: always floating, centered.
hl.window_rule({
    name   = "float-luma",
    match  = { class = "^luma-rust$" },
    float  = true,
    center = true,
})

-- niri: Firefox picture-in-picture floats (and here also stays on every workspace, in the
-- bottom-right corner).
hl.window_rule({
    name  = "firefox-pip",
    match = { class = "^firefox$", title = "^Picture-in-Picture$" },
    float = true,
    pin   = true,
    size  = "640 360",
    move  = "monitor_w-656 monitor_h-376",
    keep_aspect_ratio = true,
})

-- niri: settings apps open tiled, not floating.
for _, class in ipairs({ "^gnome-control-center$", "^pavucontrol$", "^nm-connection-editor$" }) do
    hl.window_rule({
        name  = "tile-" .. class:gsub("[^%w]", ""),
        match = { class = class },
        tile  = true,
    })
end

-- niri: Steam's notification toasts in the bottom-right corner, without stealing focus.
hl.window_rule({
    name  = "steam-toasts",
    match = { class = "^steam$", title = "^notificationtoasts_\\d+_desktop$" },
    float = true,
    no_initial_focus = true,
    move  = "monitor_w-410 monitor_h-110",
})

-- niri: Ghostty opens maximized.
hl.window_rule({
    name  = "ghostty-maximized",
    match = { class = "^com\\.mitchellh\\.ghostty$" },
    maximize = true,
})


---------------------------
---- WORKSPACE RULES ------
---------------------------
-- Workspaces 1–5 live on the external monitor, whichever one is plugged in, and 6–10 on the
-- laptop screen. Nothing is tied to a particular monitor: each time a monitor is added or
-- removed (and on every config load) the rules are rewritten for what's connected, and
-- existing workspaces are moved where they belong. With no external monitor, all ten are
-- on the laptop.

-- The laptop's own panel, whatever number it gets (eDP-1, eDP-2, …; LVDS/DSI on some
-- machines). Everything else counts as external, any brand or connector.
local function is_builtin(m)
    return m.name:match("^eDP") or m.name:match("^LVDS") or m.name:match("^DSI")
end

local laptop = "eDP-1"   -- updated from what's connected each time

local function external_monitor()
    for _, m in ipairs(hl.get_monitors()) do
        if not is_builtin(m) and m.enabled and not m.is_mirror then return m end
    end
    return nil
end

local function home_of(i, external)
    if i <= 5 and external then return external.name end
    return laptop
end

local function arrange_workspaces()
    for _, m in ipairs(hl.get_monitors()) do
        if is_builtin(m) then laptop = m.name break end
    end
    local external = external_monitor()

    -- Rules: new workspaces open on the right screen. Re-adding a rule replaces it.
    for i = 1, 10 do
        hl.workspace_rule({
            workspace = tostring(i),
            monitor   = home_of(i, external),
            default   = (i == 1 and external ~= nil) or i == 6,
        })
    end

    -- Existing workspaces: move any that are on the wrong screen.
    for _, w in ipairs(hl.get_workspaces()) do
        local id = w.id
        if id and id >= 1 and id <= 10 and w.monitor and w.monitor.name ~= home_of(id, external) then
            hl.dispatch(hl.dsp.workspace.move({ monitor = home_of(id, external), workspace = tostring(id) }))
        end
    end

    -- Each screen should show one of its own workspaces (a fresh monitor otherwise opens on
    -- the first free number, like 11). Show 1 on the external screen and 6 on the laptop when
    -- they're showing something outside their range, then put focus back.
    local focused = hl.get_active_monitor()
    for _, m in ipairs(hl.get_monitors()) do
        local lo, hi, first = 6, 10, 6
        if external and m.name == external.name then lo, hi, first = 1, 5, 1 end
        if not external then lo, hi, first = 1, 10, 1 end
        local shown = m.active_workspace and m.active_workspace.id
        if not shown or shown < lo or shown > hi then
            hl.dispatch(hl.dsp.focus({ monitor = m.name }))
            hl.dispatch(hl.dsp.focus({ workspace = first }))
        end
    end
    if focused then hl.dispatch(hl.dsp.focus({ monitor = focused.name })) end
end

arrange_workspaces()
hl.on("monitor.added",   function() arrange_workspaces() end)
hl.on("monitor.removed", function() arrange_workspaces() end)
