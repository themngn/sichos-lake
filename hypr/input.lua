---------------
---- INPUT ----
---------------

-- Pen tablet settings from the Control Center's Pen tablet page
-- (quickshell/modules/TabletSettings.qml, which also applies them live and
-- precomputes the active area, in mm, from the tablet's size -- this side
-- just reads the numbers). No file = Hyprland's defaults: the whole tablet
-- over every monitor.
local tablet = (function()
    local f = io.open(os.getenv("HOME") .. "/.config/quickshell/tablet.json", "r")
    local s = ""
    if f then
        s = f:read("*a") or ""
        f:close()
    end
    local function num(key, default)
        return tonumber(s:match('"' .. key .. '"%s*:%s*(%-?[%d%.]+)')) or default
    end
    local function bool(key)
        return s:match('"' .. key .. '"%s*:%s*true') ~= nil
    end
    local a = {}
    for n in (s:match('"activeArea"%s*:%s*%[([^%]]*)%]') or ""):gmatch("%-?[%d%.]+") do
        a[#a + 1] = tonumber(n)
    end
    if #a ~= 4 then a = { 0, 0, 0, 0 } end
    return {
        output = s:match('"output"%s*:%s*"([%w%-]*)"') or "",
        -- Same numbers as monitor transforms: 1 = 90°, 2 = 180°, 3 = 270°.
        transform = math.floor(num("rotation", 0) / 90) % 4,
        relative = bool("relative"),
        hideCursor = bool("hideCursor"),
        pressureMin = num("pressureMin", 0),
        pressureMax = num("pressureMax", 1),
        area = a,
    }
end)()

-- Mouse, touchpad and swipe settings from Settings > Mouse & Touchpad
-- (quickshell/modules/MouseSettings.qml, which also applies them live). No
-- file, or a key missing from it = the values below, which are what this
-- file hardcoded before the page existed.
local pointer = (function()
    local f = io.open(os.getenv("HOME") .. "/.config/quickshell/pointer.json", "r")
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
    return {
        sensitivity        = num("sensitivity", 0),
        -- Hyprland rejects "" here (only adaptive/flat/custom); adaptive is
        -- libinput's own default
        accelProfile       = (s:match('"accelProfile"%s*:%s*"(%a+)"') == "flat") and "flat" or "adaptive",
        leftHanded         = bool("leftHanded", false),
        scrollFactor       = num("scrollFactor", 1),
        followMouse        = math.floor(num("followMouse", 1)),
        naturalScroll      = bool("naturalScroll", true),
        tapToClick         = bool("tapToClick", true),
        disableWhileTyping = bool("disableWhileTyping", true),
        clickfinger        = bool("clickfinger", false),
        middleEmulation    = bool("middleEmulation", false),
        touchpadScroll     = num("touchpadScroll", 1),
        swipe              = bool("swipe", true),
        swipeFingers       = math.floor(num("swipeFingers", 3)),
        swipeInvert        = bool("swipeInvert", true),
    }
end)()

-- Keyboard settings from Settings > Keyboard
-- (quickshell/modules/KeyboardSettings.qml, which also applies them live).
-- No file, or a key missing from it = the values below, which are what
-- this file hardcoded before the page existed.
local keyboard = (function()
    local f = io.open(os.getenv("HOME") .. "/.config/quickshell/keyboard.json", "r")
    local s = ""
    if f then
        s = f:read("*a") or ""
        f:close()
    end
    local function str(key, default)
        -- xkb codes/options only: letters, digits, _ - : , (no quoting to get wrong)
        local v = s:match('"' .. key .. '"%s*:%s*"([%w_%-:,%(%)]*)"')
        return v or default
    end
    local function num(key, default)
        return tonumber(s:match('"' .. key .. '"%s*:%s*(%-?[%d%.]+)')) or default
    end
    local caps, compose = str("caps", ""), str("compose", "")
    local opts = {}
    if caps ~= "" then opts[#opts + 1] = caps end
    if compose ~= "" then opts[#opts + 1] = compose end
    local layouts = str("layouts", "us,ua")
    return {
        layouts     = layouts ~= "" and layouts or "us,ua",
        options     = table.concat(opts, ","),
        repeatRate  = math.floor(num("repeatRate", 25)),
        repeatDelay = math.floor(num("repeatDelay", 600)),
        numlock     = s:match('"numlock"%s*:%s*true') ~= nil,
    }
end)()

hl.config({
    input = {
        kb_layout  = keyboard.layouts,
        kb_variant = "",
        kb_model   = "",
        kb_options = keyboard.options,
        kb_rules   = "",

        repeat_rate        = keyboard.repeatRate,
        repeat_delay       = keyboard.repeatDelay,
        numlock_by_default = keyboard.numlock,

        follow_mouse  = pointer.followMouse,
        sensitivity   = pointer.sensitivity, -- -1.0 - 1.0, 0 means no modification.
        accel_profile = pointer.accelProfile,
        left_handed   = pointer.leftHanded,
        scroll_factor = pointer.scrollFactor,

        touchpad = {
            natural_scroll          = pointer.naturalScroll,
            tap_to_click            = pointer.tapToClick,
            disable_while_typing    = pointer.disableWhileTyping,
            clickfinger_behavior    = pointer.clickfinger,
            middle_button_emulation = pointer.middleEmulation,
            scroll_factor           = pointer.touchpadScroll,
        },

        tablet = {
            output               = tablet.output,
            transform            = tablet.transform,
            relative_input       = tablet.relative,
            active_area_size     = { tablet.area[1], tablet.area[2] },
            active_area_position = { tablet.area[3], tablet.area[4] },
        },

        tablettool = {
            pressure_range_min = tablet.pressureMin,
            pressure_range_max = tablet.pressureMax,
        },
    },

    cursor = {
        hide_on_tablet = tablet.hideCursor,
    },

    gestures = {
        workspace_swipe_invert = pointer.swipeInvert,
    },
})

if pointer.swipe then
    hl.gesture({
        fingers = pointer.swipeFingers,
        direction = "horizontal",
        action = "workspace"
    })
end

-- Example per-device config
-- See https://wiki.hypr.land/Configuring/Advanced-and-Cool/Devices/ for more
hl.device({
    name        = "epic-mouse-v1",
    sensitivity = -0.5,
})
