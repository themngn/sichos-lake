-------------------------------
---- ENVIRONMENT VARIABLES ----
-------------------------------

-- See https://wiki.hypr.land/Configuring/Advanced-and-Cool/Environment-variables/

-- Cursor size from Settings > Accessibility (quickshell/modules/LookSettings.qml,
-- look.json); 24 without one. Read at startup only, like any env.
local cursorSize = (function()
    local f = io.open(os.getenv("HOME") .. "/.config/quickshell/look.json", "r")
    if not f then return 24 end
    local s = f:read("*a") or ""
    f:close()
    local n = tonumber(s:match('"cursorSize"%s*:%s*(%d+)'))
    return (n and n >= 16 and n <= 96) and n or 24
end)()
hl.env("XCURSOR_SIZE", tostring(cursorSize))
hl.env("HYPRCURSOR_SIZE", tostring(cursorSize))

-- Force dark theme across GTK/Qt apps
hl.env("GTK_THEME", "adw-gtk3-dark")
hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")
