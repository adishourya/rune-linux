-- Keybindings, carried over from niri (~/.config/quickshell/glass/niri/binds.kdl).
-- niri's column binds map onto dwindle: "column" left/right is the window left/right, and
-- column width / window height resize the focused window. glass (niri-only) actions are
-- replaced with standalone tools: the rune launcher + cliphist, grim + slurp, logind, the rune bar's
-- media IPC. Bind descriptions mirror niri's hotkey-overlay titles.

---------------------
---- MY PROGRAMS ----
---------------------

local home        = os.getenv("HOME")
local terminal    = "runeterm"   -- from PATH (~/.local/bin here, /usr/bin on rune-linux)
local ghostty     = home .. "/.local/bin/ghostty"
local fileManager = "dolphin"
local menu        = "hyprlauncher"
local scripts     = home .. "/.config/hypr/scripts"

local mod = "SUPER"
local function key(k) return mod .. " + " .. k end
local function exec(cmd) return hl.dsp.exec_cmd(cmd) end


------------------------------
---- APPS & LAUNCHERS --------
------------------------------

hl.bind(key("Return"), exec(terminal),                 { desc = "Open Terminal" })
-- The rune bar's launcher (Launcher.qml): apps, clipboard history, files in ~, qalc maths.
-- hl.bind(key("D"),         exec("qs -c rune ipc call launcher toggle"),      { desc = "Application Launcher" })
hl.bind(key("a"),     exec("qs -c rune ipc call launcher toggle"),      { desc = "Application Launcher" })
hl.bind(key("t"), exec("qs -c rune ipc call launcher open files"),  { desc = "Find File" })
-- hl.bind(key("equal"),     exec("qs -c rune ipc call launcher open calc"),   { desc = "Calculator" })
hl.bind(key("q"),     exec("qs -c rune ipc call launcher open calc"),   { desc = "Calculator" })
hl.bind(key("d"), exec("qs -c rune ipc call launcher open dict"),   { desc = "Dictionary" })
-- hl.bind(key("R"),      exec(menu),                     { desc = "Application Launcher" })
hl.bind(key("C"),         exec("qs -c rune ipc call launcher open clip"),   { desc = "Clipboard History" })
hl.bind(key("N"),      exec("dunstctl history-pop"),   { desc = "Notification History" })
hl.bind(key("SHIFT + N"), exec("dunstctl close-all"),  { desc = "Dismiss Notifications" })
-- hl.bind("CTRL + ALT + Delete", exec(ghostty .. " -e sh -c 'btop || htop || top'"), { desc = "Task Manager" })
-- Files (Files.qml): a file manager with yazi's columns and keys.
hl.bind(key("y"), exec("qs -c rune ipc call files toggle"),   { desc = "File Manager" })


------------------------------
---- SESSION & POWER ---------
------------------------------

hl.bind(key("SHIFT + E"), exec("command -v hyprshutdown >/dev/null 2>&1 && hyprshutdown || hyprctl dispatch 'hl.dsp.exit()'"), { desc = "Quit Hyprland" })


------------------------------
---- SCREENSHOTS -------------
------------------------------

hl.bind("Print",               exec(scripts .. "/screenshot.sh region"), { desc = "Screenshot: Region" })
hl.bind(key("SHIFT + P"),      exec(scripts .. "/screenshot.sh region"), { desc = "Screenshot: Region" })
hl.bind("CTRL + Print",        exec(scripts .. "/screenshot.sh screen"), { desc = "Screenshot: Full Screen" })
hl.bind("XF86Launch1",         exec(scripts .. "/screenshot.sh region"), { desc = "Screenshot: Region" })
hl.bind("CTRL + XF86Launch1",  exec(scripts .. "/screenshot.sh screen"), { desc = "Screenshot: Full Screen" })
hl.bind("ALT + XF86Launch1",   exec(scripts .. "/screenshot.sh window"), { desc = "Screenshot: Window" })


------------------------------
---- AUDIO & MEDIA -----------
------------------------------

-- Each shows a dunst popup with a meter (scripts/osd.sh).
hl.bind("XF86AudioRaiseVolume", exec(scripts .. "/volume.sh up"),   { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", exec(scripts .. "/volume.sh down"), { locked = true, repeating = true })
hl.bind("XF86AudioMute",        exec(scripts .. "/volume.sh mute"), { locked = true })
hl.bind("XF86AudioMicMute",     exec(scripts .. "/mic.sh mute"),    { locked = true })
-- No playerctl here: the rune bar handles media over IPC (Media.qml).
hl.bind("XF86AudioPlay",  exec("qs -c rune ipc call media playPause"), { locked = true })
hl.bind("XF86AudioPause", exec("qs -c rune ipc call media playPause"), { locked = true })
hl.bind("XF86AudioNext",  exec("qs -c rune ipc call media next"),      { locked = true })
hl.bind("XF86AudioPrev",  exec("qs -c rune ipc call media previous"),  { locked = true })


------------------------------
---- DISPLAY & MONITORS ------
------------------------------

-- No brightnessctl here: logind sets the backlight (scripts/brightness.sh).
hl.bind("XF86MonBrightnessUp",   exec(scripts .. "/brightness.sh up"),   { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", exec(scripts .. "/brightness.sh down"), { locked = true, repeating = true })

hl.bind(key("CTRL + H"),     hl.dsp.focus({ monitor = "l" }))
hl.bind(key("CTRL + J"),     hl.dsp.focus({ monitor = "d" }))
hl.bind(key("CTRL + K"),     hl.dsp.focus({ monitor = "u" }))
hl.bind(key("CTRL + L"),     hl.dsp.focus({ monitor = "r" }))
-- hl.bind(key("CTRL + left"),  hl.dsp.focus({ monitor = "l" }))
-- hl.bind(key("CTRL + right"), hl.dsp.focus({ monitor = "r" }))


------------------------------
---- WINDOWS -----------------
------------------------------

hl.bind(key("X"),         hl.dsp.window.close(), { desc = "Close Window" })
hl.bind(key("F"),         hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }), { desc = "Fullscreen" })
hl.bind(key("SHIFT + F"), hl.dsp.window.fullscreen({ mode = "maximized",  action = "toggle" }), { desc = "Maximize" })
hl.bind(key("SHIFT + T"), hl.dsp.window.float({ action = "toggle" }), { desc = "Toggle Floating" })
hl.bind(key("P"),         hl.dsp.window.pseudo())                  -- dwindle
hl.bind(key("W"),         hl.dsp.layout("togglesplit"))            -- dwindle

-- Focus: niri's columns (H/L) and windows within them (J/K), plus arrows.
hl.bind(key("H"),     hl.dsp.focus({ direction = "left" }))
hl.bind(key("L"),     hl.dsp.focus({ direction = "right" }))
hl.bind(key("J"),     hl.dsp.focus({ direction = "down" }))
hl.bind(key("K"),     hl.dsp.focus({ direction = "up" }))
-- hl.bind(key("left"),  hl.dsp.focus({ direction = "left" }))
-- hl.bind(key("right"), hl.dsp.focus({ direction = "right" }))
-- hl.bind(key("up"),    hl.dsp.focus({ direction = "up" }))
-- hl.bind(key("down"),  hl.dsp.focus({ direction = "down" }))

-- Move the window.
hl.bind(key("SHIFT + H"), hl.dsp.window.move({ direction = "left" }))
hl.bind(key("SHIFT + L"), hl.dsp.window.move({ direction = "right" }))
hl.bind(key("SHIFT + J"), hl.dsp.window.move({ direction = "down" }))
hl.bind(key("SHIFT + K"), hl.dsp.window.move({ direction = "up" }))

-- Width (niri: column width ±10%) and height (window height ±10%).
-- hl.bind(key("equal"),         hl.dsp.window.resize({ x = 256,  y = 0,    relative = true }), { repeating = true })
-- hl.bind(key("minus"),         hl.dsp.window.resize({ x = -256, y = 0,    relative = true }), { repeating = true })
-- hl.bind(key("SHIFT + equal"), hl.dsp.window.resize({ x = 0,    y = 160,  relative = true }), { repeating = true })
-- hl.bind(key("SHIFT + minus"), hl.dsp.window.resize({ x = 0,    y = -160, relative = true }), { repeating = true })

-- Mouse: drag to move, right-drag to resize; horizontal scroll moves focus.
hl.bind(key("mouse:272"), hl.dsp.window.drag(),   { mouse = true })
hl.bind(key("mouse:273"), hl.dsp.window.resize(), { mouse = true })
hl.bind(key("mouse_left"),          hl.dsp.focus({ direction = "left" }))
hl.bind(key("mouse_right"),         hl.dsp.focus({ direction = "right" }))
hl.bind(key("CTRL + mouse_left"),   hl.dsp.window.move({ direction = "left" }))
hl.bind(key("CTRL + mouse_right"),  hl.dsp.window.move({ direction = "right" }))

-- hl.bind("SUPER SHIFT", "right", "movewindow", "mon:+1")
-- hl.bind("SUPER SHIFT", "left", "movewindow", "mon:-1")


hl.bind("SUPER + CTRL + SHIFT + H", hl.dsp.window.move({ direction = "l" }))
hl.bind("SUPER + CTRL + SHIFT + L", hl.dsp.window.move({ direction = "r" }))


------------------------------
---- WORKSPACES --------------
------------------------------

-- 1–5 are on the LG ultrawide, 6–10 on the laptop (rules.lua). Super+0 is workspace 10.
for i = 1, 10 do
    local k = tostring(i % 10)
    hl.bind(key(k),             hl.dsp.focus({ workspace = i }))
    hl.bind(key("SHIFT + " .. k), hl.dsp.window.move({ workspace = i }))
end

-- Next / previous (niri: workspace down / up). r±1 can reach the empty one past the end.
-- hl.bind(key("U"),         hl.dsp.focus({ workspace = "r+1" }))
-- hl.bind(key("I"),         hl.dsp.focus({ workspace = "r-1" }))
-- hl.bind(key("Next"),      hl.dsp.focus({ workspace = "r+1" }))   -- Page_Down
-- hl.bind(key("Prior"),     hl.dsp.focus({ workspace = "r-1" }))   -- Page_Up
hl.bind(key("mouse_down"), hl.dsp.focus({ workspace = "e+1" }))
hl.bind(key("mouse_up"),   hl.dsp.focus({ workspace = "e-1" }))

-- Move the window up a workspace (niri: move-column-to-workspace-up).
-- hl.bind(key("CTRL + I"),        hl.dsp.window.move({ workspace = "r-1" }))
-- hl.bind(key("CTRL + up"),       hl.dsp.window.move({ workspace = "r-1" }))
-- hl.bind(key("CTRL + mouse_up"), hl.dsp.window.move({ workspace = "r-1" }))

-- Scratchpad (Hyprland's special workspace).
-- hl.bind(key("S"),         hl.dsp.workspace.toggle_special("magic"))
-- hl.bind(key("SHIFT + S"), hl.dsp.window.move({ workspace = "special:magic" }))
