---------------------
---- MY PROGRAMS ----
---------------------

-- Set programs that you use
local M = {}

M.terminal    = "kitty"
-- --new-window: a plain `nautilus` raises the window that's already open
-- instead of opening another (it's a single-instance GApplication). Same as
-- the Exec= in Nautilus's own .desktop, which default-apps.py copies here.
M.fileManager = "nautilus --new-window"
M.browser     = "firefox"

-- Settings > Apps > Default Apps (quickshell/scripts/default-apps.py) writes
-- its picks to programs.json; they win over the values above, which stay
-- the fallback (install.sh's browser choice patches them in place, and
-- update.sh carries that over). Binds take these at load, so the page
-- reloads Hyprland after a change.
do
    local f = io.open(os.getenv("HOME") .. "/.config/quickshell/programs.json", "r")
    if f then
        local s = f:read("*a") or ""
        f:close()
        for _, key in ipairs({ "terminal", "fileManager", "browser" }) do
            -- JSON strings without escapes only; default-apps.py never writes a quote
            local v = s:match('"' .. key .. '"%s*:%s*"([^"\\]+)"')
            if v and v ~= "" then M[key] = v end
        end
    end
end

return M
