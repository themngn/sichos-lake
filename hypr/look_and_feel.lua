-----------------------
---- LOOK AND FEEL ----
-----------------------

-- Window and effect settings from the Settings app (Windows & Workspaces,
-- Transparency & Effects, Accessibility -- quickshell/modules/LookSettings.qml,
-- which also applies them live). No file, or a key missing from it = the
-- values below, which are what this file hardcoded before the pages existed.
local look = (function()
    local f = io.open(os.getenv("HOME") .. "/.config/quickshell/look.json", "r")
    local s = ""
    if f then
        s = f:read("*a") or ""
        f:close()
    end
    local function num(key, default)
        return tonumber(s:match('"' .. key .. '"%s*:%s*(%-?[%d%.]+)')) or default
    end
    local function bool(key, default)
        local v = s:match('"' .. key .. '"%s*:%s*(%a+)')
        if v == "true" then return true elseif v == "false" then return false end
        return default
    end
    -- Only layouts this config sets up (layouts.lua); anything else would
    -- be a config error
    local layout = s:match('"layout"%s*:%s*"(%a+)"')
    if layout ~= "master" and layout ~= "scrolling" then layout = "dwindle" end
    return {
        layout         = layout,
        gapsIn         = math.floor(num("gapsIn", 0)),
        gapsOut        = math.floor(num("gapsOut", 0)),
        rounding       = math.floor(num("rounding", 0)),
        dimInactive    = bool("dimInactive", false),
        resizeOnBorder = bool("resizeOnBorder", false),
        animations     = bool("animations", true),
        cursorHide     = num("cursorHide", 0),
        hideOnKeyPress = bool("hideOnKeyPress", false),
    }
end)()

-- Refer to https://wiki.hypr.land/Configuring/Basics/Variables/
hl.config({
    general = {
        gaps_in  = look.gapsIn,
        gaps_out = look.gapsOut,

        border_size = 0,

        col = {
            active_border   = "rgba(00000000)",
            inactive_border = "rgba(00000000)",
        },

        -- Set to true to enable resizing windows by clicking and dragging on borders and gaps
        resize_on_border = look.resizeOnBorder,

        -- Please see https://wiki.hypr.land/Configuring/Advanced-and-Cool/Tearing/ before you turn this on
        allow_tearing = false,

        layout = look.layout,
    },

    decoration = {
        rounding       = look.rounding,
        rounding_power = 2, -- Hyprland 0.57+ rejects < 1; no effect while rounding = 0

        -- Change transparency of focused and unfocused windows
        active_opacity   = 1.0,
        inactive_opacity = 1.0,

        dim_inactive = look.dimInactive,

        shadow = {
            enabled = false,
        },

        -- Enabled only so quickshell's menus/popups can be frosted glass
        -- (layer rules in window_rules.lua); application windows are
        -- excluded there with a catch-all no_blur rule, so e.g. kitty's
        -- 0.8 background_opacity stays plain see-through, not blurred.
        -- size/passes for a soft macOS-style frost rather than the old
        -- barely-there 3/1.
        blur = {
            enabled   = true,
            size      = 8,
            passes    = 3,
            vibrancy  = 0.1696,
            -- Darkens what's seen through the glass (default 0.8172). Over a
            -- white page the cards' translucent fill came out light gray and
            -- their dim text unreadable; only quickshell menus are blurred
            -- (see window_rules.lua), so this touches nothing else.
            brightness = 0.45,
        },
    },

    animations = {
        enabled = look.animations,
    },

    cursor = {
        inactive_timeout  = look.cursorHide,
        hide_on_key_press = look.hideOnKeyPress,
    },
})

-- Default curves and animations, see https://wiki.hypr.land/Configuring/Advanced-and-Cool/Animations/
hl.curve("easeOutQuint",   { type = "bezier", points = { {0.23, 1},    {0.32, 1}    } })
hl.curve("easeInOutCubic", { type = "bezier", points = { {0.65, 0.05}, {0.36, 1}    } })
hl.curve("linear",         { type = "bezier", points = { {0, 0},       {1, 1}       } })
hl.curve("almostLinear",   { type = "bezier", points = { {0.5, 0.5},   {0.75, 1}    } })
hl.curve("quick",          { type = "bezier", points = { {0.15, 0},    {0.1, 1}     } })

-- Default springs
hl.curve("easy",           { type = "spring", mass = 1, stiffness = 238.1191, dampening = 24.21279333 })

hl.animation({ leaf = "global",        enabled = true,  speed = 10,   bezier = "default" })
hl.animation({ leaf = "border",        enabled = true,  speed = 5.39, bezier = "easeOutQuint" })
hl.animation({ leaf = "windows",       enabled = true,  speed = 4.79, spring = "easy" })
hl.animation({ leaf = "windowsIn",     enabled = true,  speed = 4.1,  spring = "easy",         style = "popin 87%" })
hl.animation({ leaf = "windowsOut",    enabled = true,  speed = 1.49, bezier = "linear",       style = "popin 87%" })
-- fadeIn/fadeOut: quickshell/Bar.qml's backdrop fade copies these (173/146ms, almostLinear).
hl.animation({ leaf = "fadeIn",        enabled = true,  speed = 1.73, bezier = "almostLinear" })
hl.animation({ leaf = "fadeOut",       enabled = true,  speed = 1.46, bezier = "almostLinear" })
hl.animation({ leaf = "fade",          enabled = true,  speed = 3.03, bezier = "quick" })
hl.animation({ leaf = "layers",        enabled = true,  speed = 3.81, bezier = "easeOutQuint" })
hl.animation({ leaf = "layersIn",      enabled = true,  speed = 4,    bezier = "easeOutQuint", style = "fade" })
hl.animation({ leaf = "layersOut",     enabled = true,  speed = 1.5,  bezier = "linear",       style = "fade" })
hl.animation({ leaf = "fadeLayersIn",  enabled = true,  speed = 1.79, bezier = "almostLinear" })
hl.animation({ leaf = "fadeLayersOut", enabled = true,  speed = 1.39, bezier = "almostLinear" })
hl.animation({ leaf = "workspaces",    enabled = true,  speed = 1.94, bezier = "almostLinear", style = "fade" })
hl.animation({ leaf = "workspacesIn",  enabled = true,  speed = 1.21, bezier = "almostLinear", style = "fade" })
hl.animation({ leaf = "workspacesOut", enabled = true,  speed = 1.94, bezier = "almostLinear", style = "fade" })
hl.animation({ leaf = "zoomFactor",    enabled = true,  speed = 7,    bezier = "quick" })

-- Ref https://wiki.hypr.land/Configuring/Basics/Workspace-Rules/
-- "Smart gaps" / "No gaps when only"
-- uncomment all if you wish to use that.
-- hl.workspace_rule({ workspace = "w[tv1]", gaps_out = 0, gaps_in = 0 })
-- hl.workspace_rule({ workspace = "f[1]",   gaps_out = 0, gaps_in = 0 })
-- hl.window_rule({
--     name  = "no-gaps-wtv1",
--     match = { float = false, workspace = "w[tv1]" },
--     border_size = 0,
--     rounding    = 0,
-- })
-- hl.window_rule({
--     name  = "no-gaps-f1",
--     match = { float = false, workspace = "f[1]" },
--     border_size = 0,
--     rounding    = 0,
-- })

-- Used to be a `for i=1,6 do hl.workspace_rule({workspace=tostring(i),
-- persistent=true}) end` block here, keeping empty pool workspaces alive
-- for the quickshell bar. Removed outright, not moved: a persistent
-- workspace_rule with no explicit `monitor` field makes Hyprland's own
-- native reconciliation force-reassign it onto whichever monitor has
-- focus on every monitor connect -- confirmed live, it was yanking
-- occupied workspaces off other monitors onto the one you happened to be
-- looking at. workspaces.lua now handles pool sizing without persistence,
-- and the bar (quickshell/modules/Workspaces.qml) fakes the always-visible
-- pills itself by reading workspaces.lua's pool-size file directly.
