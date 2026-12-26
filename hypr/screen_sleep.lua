-----------------------
----  SCREEN SLEEP ----
-----------------------

-- Turning the screens off and on when idle: SichosDpms.off() / .on(), called by
-- hypridle.conf's listeners through `hyprctl eval`.
--
-- Normally that's dpms on every monitor. But some monitors drop off the link in
-- standby and come straight back: the Gigabyte MO27Q2A (OLED, HDMI) does, ~15s
-- after dpms off, every single time -- and Hyprland lights a returning output
-- like a newly plugged one, so the lock screen sat on the OLED while the others
-- slept. Turning it off again only repeats the cycle (tried: 5 out of 5, 19s
-- apart). So such a monitor keeps its signal and is shown pure black instead
-- (black.frag, and no pointer: it's a hardware plane the shader doesn't cover).
-- On an OLED that's as good as off: a black pixel is unlit. The shader is
-- global, which is fine, since every other monitor is asleep at the time.
--
-- Which monitors do this is learned: one that disappears and returns shortly
-- after off() is written to NO_STANDBY, by its description (the connector name
-- changes with the port). Delete the file to try real standby again, e.g. after
-- changing the monitor's input auto-switch setting or cable.
local NO_STANDBY   = os.getenv("HOME") .. "/.local/state/sichos/no-standby-monitors"
local BLACK        = os.getenv("HOME") .. "/.config/hypr/black.frag"
local LEARN_S      = 60 -- only this soon after off(): a suspend/resume or a real unplug later isn't this
local FLAP_S       = 5  -- gone for at most this long (seen: 1-2s)

local noStandby = {}
local f = io.open(NO_STANDBY, "r")
if f then
    for line in f:lines() do
        if line ~= "" then noStandby[line] = true end
    end
    f:close()
end

local offAt = nil  -- os.time() of the off() in force
local goneAt = {}  -- output name -> when it disappeared during it
local isBlack = false

local function black(on)
    isBlack = on
    hl.config({
        decoration = { screen_shader = on and BLACK or "" },
        cursor     = { invisible = on },
    })
end

-- A reload forgets isBlack, so never carry a black screen over one
black(false)

SichosDpms = {}

function SichosDpms.off()
    -- A second listener firing (idle and lock screen both have one) keeps the
    -- first one's time
    offAt = offAt or os.time()
    local anyBlack = false
    for _, m in ipairs(hl.get_monitors()) do
        if noStandby[m.description] then
            anyBlack = true
        elseif m.dpms_status then
            hl.dispatch(hl.dsp.dpms({ action = "off", monitor = m.name }))
        end
    end
    if anyBlack then black(true) end
end

function SichosDpms.on()
    offAt = nil
    goneAt = {}
    -- on() also runs on the first input after any 30s pause (hypridle.conf)
    if isBlack then black(false) end
    -- A table: the string form, dpms("on"), ignores its argument and toggles
    hl.dispatch(hl.dsp.dpms({ action = "on" }))
end

hl.on("monitor.removed", function(mon)
    if offAt then goneAt[mon.name] = os.time() end
end)

hl.on("monitor.added", function(mon)
    local desc = mon.description
    if not offAt or not desc then return end
    local gone = goneAt[mon.name]
    if gone and gone - offAt <= LEARN_S and os.time() - gone <= FLAP_S and not noStandby[desc] then
        noStandby[desc] = true
        local out = io.open(NO_STANDBY, "a")
        if out then
            out:write(desc, "\n")
            out:close()
        end
    end
    -- Already known, or just learned: black it now, it came back lit
    if noStandby[desc] then black(true) end
end)
