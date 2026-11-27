---------------
---- LID ----
---------------
-- Closing the lid with no external monitor suspends, and opening it wakes the laptop: that's
-- logind (system/logind.conf.d/lid.conf). With an external monitor connected, logind leaves
-- the lid alone so you keep working; here the laptop's own panel goes off while the lid is
-- closed (its workspaces move to the external monitor) and comes back when it opens.

local monitors = require("monitors")
local external_connected = monitors.external_connected

-- The built-in panel, as hyprland.lua sets it up (found by name: eDP-1, eDP-2, LVDS-1, …).
-- `disabled = false` matters: a rule that only sets the mode doesn't bring a disabled output back.
local function panel()
    return { output = monitors.builtin() or "eDP-1", mode = "highres", position = "0x0", scale = 1, disabled = false }
end

-- The lid's state file: /proc/acpi/button/lid/LID/state here, LID0 or similar elsewhere.
local function lid_state_file()
    local p = io.popen("ls /proc/acpi/button/lid 2>/dev/null")
    local name = p and p:read("*l")
    if p then p:close() end
    return name and ("/proc/acpi/button/lid/" .. name .. "/state") or nil
end

local function lid_closed()
    local path = lid_state_file()
    local f = path and io.open(path, "r")
    if not f then return false end
    local state = f:read("*a") or ""
    f:close()
    return state:find("closed") ~= nil
end

hl.bind("switch:on:Lid Switch", function()
    if external_connected() then
        hl.monitor({ output = panel().output, disabled = true })
    end
end, { locked = true, desc = "Lid closed: laptop panel off while docked" })

hl.bind("switch:off:Lid Switch", function()
    hl.monitor(panel())
end, { locked = true, desc = "Lid opened: laptop panel back on" })

-- Starting (or reloading the config) docked with the lid already closed.
if lid_closed() and external_connected() then
    hl.monitor({ output = panel().output, disabled = true })
end
