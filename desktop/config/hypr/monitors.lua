-- Which monitor is the laptop's own panel, on any machine: eDP-1, eDP-2, …, or LVDS / DSI on
-- some. Everything else counts as external, any brand or connector. Used by lid.lua, solo.lua
-- and rules.lua.
local M = {}

function M.is_builtin(m)
    return (m.name:match("^eDP") or m.name:match("^LVDS") or m.name:match("^DSI")) ~= nil
end

-- The built-in panel's name (disabled ones included, so it's found with the lid closed),
-- or nil on a desktop.
function M.builtin()
    for _, m in ipairs(hl.get_monitors({ all = true }) or {}) do
        if M.is_builtin(m) then return m.name end
    end
    return nil
end

-- Whether any monitor other than the built-in panel is connected.
function M.external_connected()
    for _, m in ipairs(hl.get_monitors({ all = true }) or {}) do
        if not M.is_builtin(m) then return true end
    end
    return false
end

return M
