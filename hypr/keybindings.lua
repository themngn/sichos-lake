---------------------
---- KEYBINDINGS ----
---------------------

local programs = require("programs")

local mainMod = "SUPER" -- Sets "Windows" key as main modifier

-- Laptop lid switch handling. Closing the lid doesn't disconnect the internal
-- panel the way unplugging a monitor does, so Hyprland keeps treating it as a
-- live output even though nothing is visible. systemd-logind's own defaults
-- already do the right thing undocked (HandleLidSwitch=suspend), and ignore
-- the lid when docked (HandleLidSwitchDocked=ignore -- which per `man
-- logind.conf` also covers "more than one display connected"). What happens
-- in that docked case is the Control Center's "Lid" tile
-- (quickshell/modules/LidSettings.qml, ~/.config/quickshell/lid-close.json).
-- The panel itself is switched by the display mode code further down
-- (applyDisplays), which owns every output's on/off state:
--   "keep"  -- turn the internal panel off, keep working on the others;
--   "sleep" -- the same, then suspend (the panel stays off if the machine
--              is woken with the lid still shut, e.g. from a USB keyboard).
-- Harmless no-op on any machine without a lid switch (desktops).
--
-- Things this got wrong before (see git log): (1) it disabled the panel
-- undocked too, where it's the *only* output -- if the re-enable doesn't
-- survive the suspend/resume that follows, it stays black until a reboot.
-- The disable still only fires when another monitor is active; the
-- re-enable stays unconditional (a no-op on an enabled panel). (2) It
-- hardcoded "eDP-1"; the panel is found by connector prefix. (3) It looked
-- the panel up in hl.get_monitors() once at load time -- empty at
-- Hyprland's start, so the lid did nothing until the next config reload.
-- The connector name now comes from /sys/class/drm, which also has it while
-- it's disabled. (4) The binds weren't `locked`, so nothing fired while
-- hyprlock was up (closing the lid on a locked session, or opening it to a
-- resume's lock screen).
local LID_SETTINGS = os.getenv("HOME") .. "/.config/quickshell/lid-close.json"

local function readAll(cmd)
    local p = io.popen(cmd)
    if not p then return "" end
    local out = p:read("*a") or ""
    p:close()
    return out
end

local function internalPanel()
    for name in readAll("ls /sys/class/drm"):gmatch("card%d+%-([%w%-]+)") do
        if name:match("^eDP") or name:match("^LVDS") or name:match("^DSI") then
            return name
        end
    end
    return nil -- desktop, or a panel naming scheme this doesn't recognize
end

local function lidCloseMode()
    local f = io.open(LID_SETTINGS, "r")
    if not f then return "keep" end
    local s = f:read("*a") or ""
    f:close()
    return s:match('"mode"%s*:%s*"(%a+)"') or "keep"
end

local function lidClosed()
    return readAll("cat /proc/acpi/button/lid/*/state 2>/dev/null"):match("closed") ~= nil
end

-- Example binds, see https://wiki.hypr.land/Configuring/Basics/Binds/ for more
hl.bind(mainMod .. " + Return", hl.dsp.exec_cmd(programs.terminal))
hl.bind(mainMod .. " + SHIFT + Return", hl.dsp.exec_cmd(programs.browser))
local closeWindowBind = hl.bind(mainMod .. " + W", hl.dsp.window.close())
-- closeWindowBind:set_enabled(false)
hl.bind(mainMod .. " + E", hl.dsp.exec_cmd(programs.fileManager))
hl.bind(mainMod .. " + SHIFT + F", hl.dsp.exec_cmd(programs.fileManager))
hl.bind(mainMod .. " + V", hl.dsp.window.float({ action = "toggle" }))
hl.bind(mainMod .. " + F", hl.dsp.window.fullscreen({ action = "toggle" }))
hl.bind(mainMod .. " + Z", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true }) -- requires playerctl, see multimedia keys below; locked so it also works from the hyprlock screen
hl.bind(mainMod .. " + L", hl.dsp.exec_cmd("hyprlock"))
hl.bind(mainMod .. " + Q", hl.dsp.exec_cmd("$HOME/.config/quickshell/scripts/open-launcher.sh Full")) -- quickshell launcher (starts quickshell first if it's down): Suggested (searches everything)
hl.bind(mainMod .. " + I", hl.dsp.exec_cmd("quickshell ipc call settings toggle")) -- Settings app (quickshell SettingsWindow.qml)
hl.bind(mainMod .. " + SHIFT + Q", hl.dsp.exec_cmd("$HOME/.config/quickshell/scripts/open-launcher.sh Apps")) -- quickshell launcher (starts quickshell first if it's down): straight into Apps
hl.bind(mainMod .. " + SHIFT + H", hl.dsp.exec_cmd("quickshell ipc call hdr toggle")) -- toggle HDR (only on monitors picked in the bar's HDR popup, see HdrSettings.qml)
hl.bind(mainMod .. " + X", hl.dsp.exec_cmd("quickshell ipc call phone toggle")) -- phone mirror: open, then hide/show (quickshell PhoneMirrorState.qml)
hl.bind(mainMod .. " + SHIFT + X", hl.dsp.exec_cmd("quickshell ipc call phone close")) -- phone mirror: disconnect
hl.bind(mainMod .. " + SHIFT + P", hl.dsp.window.pseudo()) -- moved off SUPER+P to free it for the display mode menu below
hl.bind(mainMod .. " + J", hl.dsp.layout("togglesplit"))    -- dwindle only

-- Display modes (SUPER + P, like Windows' Win+P), for a machine with a
-- built-in panel plus at least one external monitor:
--   "extend"   -- every output on, laid out as monitors.lua says;
--   "mirror"   -- the externals show the built-in panel's picture;
--   "external" -- the built-in panel off;
--   "internal" -- the externals off.
-- quickshell's DisplayModeMenu.qml (SUPER+P), Settings > Displays and the
-- Display popup all call SichosDisplayMode.set(mode), defined below, through
-- `hyprctl eval`. The physical Fn+F7 key sends the XF86DisplayToggle keysym
-- for that same Windows feature (see the git history for this file's own
-- investigation of that key), but isn't bound here too: it fires a real SUPER
-- keydown as part of its own hardware chord (confirmed live via `libinput
-- debug-events`), so wiring both triggers to one dispatcher risked them
-- racing each other -- SUPER+P alone is enough.
--
-- The one rule everything below keeps: never turn off the only display. The
-- externals are only disabled while the lid is open, and the panel only once
-- another output is really up; with no external connected the mode goes back
-- to "extend".
--
-- Layout: parsed from monitors.lua at config load, after it (required before
-- this file, see hyprland.lua) has already applied this machine's real layout
-- -- restoring from this rather than Hyprland's generic "auto" placement keeps
-- "extend" landing back on the deliberate per-machine layout monitors.lua
-- configured (e.g. this machine's L-shaped 3-monitor arrangement) instead of
-- whatever auto-placement would produce. A monitor hotplugged later (an
-- actual projector plugged in after startup, the real-world case this bind
-- is for) has no snapshot entry, so it falls back to "preferred"/"auto".
--
-- Originally read live `is_mirror` off each monitor instead of tracking this
-- itself, on the theory that would keep this bind from ever getting out of
-- sync with an external hotplug or a manual `hyprctl` change -- confirmed
-- live that `is_mirror` never actually flips true after this bind's own
-- `hl.monitor({ mirror = ... })` call, so that check always read "not
-- currently mirroring" and every press just re-applied mirror (never
-- toggled back to extend). A plain Lua local for the on/off state has its
-- own problem, also confirmed live and already hit once here: `hyprctl
-- reload` -- which is what every file-save-triggered reload in this whole
-- repo is -- calls Hyprland's reinitLuaState(), which lua_close()s and
-- recreates the *entire* Lua VM (see workspaces.lua's own comment on this
-- same fact), wiping any plain local back to whatever this file
-- initializes it to. That's what actually caused DP-2 to get stuck
-- mirrored looking "missing" earlier -- not the toggle logic itself, but
-- state that only lived in memory disagreeing with what monitors.lua had
-- just forced onto the real displays. Persisting to disk like
-- workspaces.lua's own STATE_FILE, and force-applying whatever it says
-- every time this file runs (not just on a keypress), keeps the two from
-- ever disagreeing again.
local STATE_DIR  = (os.getenv("XDG_STATE_HOME") or (os.getenv("HOME") .. "/.local/state")) .. "/sichos"
local STATE_FILE = STATE_DIR .. "/hypr-displaymode.lua"

-- The state file holds { mode = "...", workspaces = snapshot-or-nil } (see
-- snapshotWorkspaces() below for the snapshot). Older versions of this file
-- wrote a bare boolean or { mirror = bool }, still accepted. MODE_FILE is
-- the same mode for quickshell (DisplayMode.qml) to watch.
local MODE_FILE = STATE_DIR .. "/display-mode.json"
local MODES = { extend = true, mirror = true, external = true, internal = true }

local function loadDisplayState()
    local chunk = loadfile(STATE_FILE)
    local ok, result = false, nil
    if chunk then ok, result = pcall(chunk) end
    if ok and type(result) == "boolean" then result = { mirror = result } end
    if not ok or type(result) ~= "table" then return { mode = "extend" } end
    if not MODES[result.mode] then result.mode = result.mirror == true and "mirror" or "extend" end
    result.mirror = nil
    return result
end

local function serialize(v)
    local t = type(v)
    if t == "number" or t == "boolean" then return tostring(v) end
    if t == "string" then return string.format("%q", v) end
    if t == "table" then
        local parts = {}
        for k, val in pairs(v) do
            local key = type(k) == "string" and ("[" .. string.format("%q", k) .. "]") or ("[" .. tostring(k) .. "]")
            table.insert(parts, key .. " = " .. serialize(val))
        end
        return "{ " .. table.concat(parts, ", ") .. " }"
    end
    return "nil"
end

local function saveDisplayState(state)
    local escapedDir = STATE_DIR:gsub("'", "'\\''")
    os.execute("mkdir -p -- '" .. escapedDir .. "'")
    local f = io.open(STATE_FILE, "w")
    if not f then return end
    f:write("return " .. serialize(state) .. "\n")
    f:close()
    local j = io.open(MODE_FILE, "w")
    if not j then return end
    j:write('{"mode":"' .. state.mode .. '"}\n')
    j:close()
end

-- Reads each output's configured settings straight out of
-- monitors.lua's own text (same technique workspaces.lua's
-- detectPrimaryOutput() uses, for the same reason) instead of snapshotting
-- live values off hl.get_monitors() -- confirmed live that a monitor mid
-- mode-negotiation right after monitors.lua's own hl.monitor() calls can
-- report width/height/refresh_rate as 0, which this file would otherwise
-- have happily stored and then force-applied back as a literal "0x0@0.00"
-- mode, wedging that output at zero resolution. Parsing the text has no
-- such race and is exactly what the user actually configured, not whatever
-- Hyprland happened to have resolved at the moment this ran.
local function parseMonitorsConfig()
    local layout = {}
    local home = os.getenv("HOME")
    local path = home and (home .. "/.config/hypr/monitors.lua")
    local f = path and io.open(path, "r")
    if not f then return layout end
    local current = nil
    for line in f:lines() do
        local output = line:match('output%s*=%s*"([^"]*)"')
        if output then current = (output ~= "") and output or nil end
        if current then
            layout[current] = layout[current] or {}
            local entry = layout[current]
            entry.mode = line:match('%f[%w]mode%s*=%s*"([^"]*)"') or entry.mode
            entry.position = line:match('position%s*=%s*"([^"]*)"') or entry.position
            entry.scale = line:match('scale%s*=%s*"?([%w%.]+)') or entry.scale
            entry.transform = tonumber(line:match('transform%s*=%s*(%d+)')) or entry.transform
            entry.vrr = tonumber(line:match('vrr%s*=%s*(%d+)')) or entry.vrr
            if line:match('disabled%s*=%s*true') then entry.disabled = true end
        end
    end
    f:close()
    return layout
end

local extendLayout = parseMonitorsConfig()

-- Which outputs exist is never asked of hl.get_monitors(): it hides a
-- monitor entirely once it's mirroring another (confirmed live: with DP-1 and
-- DP-2 both set to `mirror = "eDP-1"` it returned only eDP-1, the same way
-- `hyprctl monitors` without "all" does), and it doesn't list a disabled one
-- either. A single `hyprctl reload` also runs this whole file twice, and the
-- second pass used to land mid-transition, see only eDP-1 and mirror nothing.
-- So: what's plugged in comes from the kernel (/sys/class/drm, unaffected by
-- either), and the outputs to set rules on are those plus everything
-- monitors.lua names. Virtual outputs (sichlink's SICHLINK-1) are in neither,
-- so no mode touches them.
local INTERNAL_PANEL = internalPanel()

local function connectedExternals()
    local names = {}
    local out = readAll("grep -x connected /sys/class/drm/card*-*/status 2>/dev/null")
    for name in out:gmatch("card%d+%-([%w%-]+)/status") do
        if name ~= INTERNAL_PANEL then table.insert(names, name) end
    end
    table.sort(names)
    return names
end

-- Outputs this Lua VM has set a rule on: a monitor monitors.lua doesn't name
-- (a projector) must still get its "disabled" rule undone after it's been
-- unplugged, or it would come back switched off.
local touched = {}

local function externalOutputs(connected)
    local set = {}
    for name in pairs(extendLayout) do set[name] = true end
    for name in pairs(touched) do set[name] = true end
    for _, name in ipairs(connected) do set[name] = true end
    if INTERNAL_PANEL then set[INTERNAL_PANEL] = nil end
    return set
end

-- An output back at its monitors.lua settings (or the catch-all's, if it has
-- no block). `mirror` is sticky -- confirmed live that a later hl.monitor()
-- call with no `mirror` field does NOT clear a previously-set one, it just
-- stays mirrored forever; "none" is the explicit clear. `disabled` is spelled
-- out for the same reason.
local function enableOutput(name)
    local saved = extendLayout[name] or {}
    touched[name] = true
    hl.monitor({
        output = name,
        mirror = "none",
        disabled = saved.disabled == true,
        mode = saved.mode or "preferred",
        position = saved.position or "auto",
        scale = saved.scale or "1",
        transform = saved.transform,
        vrr = saved.vrr,
    })
end

-- Turns the panel off once something else is really showing a picture,
-- polling while the outputs just re-enabled come up; gives up (panel stays on)
-- if nothing does. `wanted` limits what counts to those names.
local PANEL_POLL_MS    = 250
local PANEL_WAIT_TRIES = 20
-- Bumped by every apply, so an older poll can't switch off a panel a newer
-- mode wants on.
local applyGeneration  = 0

local function panelOffWhenCovered(wanted, generation, attempt)
    if generation ~= applyGeneration then return end
    for _, m in ipairs(hl.get_monitors()) do
        if m.name ~= INTERNAL_PANEL and (not wanted or wanted[m.name]) and (m.width or 0) > 0 then
            hl.monitor({ output = INTERNAL_PANEL, disabled = true })
            return
        end
    end
    if attempt >= PANEL_WAIT_TRIES then return end
    hl.timer(function() panelOffWhenCovered(wanted, generation, attempt + 1) end,
        { timeout = PANEL_POLL_MS, type = "oneshot" })
end

local displayState = loadDisplayState()
local appliedSignature = nil
-- The mode and outputs the externals' rules were last sent for
local appliedExternals = nil

-- What the saved mode comes to right now. A shut lid leaves only the externals
-- to show anything, so "mirror" and "internal" wait for it to open.
local function effectiveMode(connected, closed)
    if #connected == 0 then return "extend", false end
    local mode = displayState.mode
    if closed then
        if mode ~= "external" then mode = "extend" end
        return mode, true
    end
    return mode, mode == "external"
end

-- Puts the outputs the way the saved mode and the lid say. Runs on every
-- config load (monitors.lua has just forced plain extend), on a mode pick, on
-- lid events and when monitors come or go; without `force` it only re-sends
-- the rules when the outcome changed. `closed` overrides the lid state for the
-- switch binds. The externals' rules only go out again when their own mode or
-- set changed (or on a forced apply with the lid left to be read), so closing
-- and opening the lid doesn't re-send modes to monitors that stay as they are.
local function applyDisplays(force, closed)
    if not INTERNAL_PANEL then return end
    local forceExternals = force and closed == nil
    if closed == nil then closed = lidClosed() end
    local connected = connectedExternals()
    -- Nothing left to project onto: back to "extend" for good, so the next
    -- monitor plugged in shows a picture instead of inheriting "Built-in only".
    if #connected == 0 and displayState.mode ~= "extend" then
        displayState = { mode = "extend" }
        saveDisplayState(displayState)
    end
    local mode, panelOff = effectiveMode(connected, closed)
    local signature = mode .. " " .. tostring(panelOff) .. " " .. table.concat(connected, ",")
    local changed = signature ~= appliedSignature
    appliedSignature = signature
    applyGeneration = applyGeneration + 1

    -- Whatever stays or comes on goes first, so there's never a moment with
    -- nothing lit.
    if (force or changed) and not panelOff then enableOutput(INTERNAL_PANEL) end
    local externalsKey = mode .. " " .. table.concat(connected, ",")
    if forceExternals or externalsKey ~= appliedExternals then
        appliedExternals = externalsKey
        for name in pairs(externalOutputs(connected)) do
            if mode == "internal" then
                -- Only what's plugged in: a disable rule on an absent output
                -- would switch it off the moment it's connected.
                for _, c in ipairs(connected) do
                    if c == name then
                        touched[name] = true
                        hl.monitor({ output = name, mirror = "none", disabled = true })
                    end
                end
            elseif mode == "mirror" then
                touched[name] = true
                hl.monitor({ output = name, mirror = INTERNAL_PANEL, disabled = false })
            else
                enableOutput(name)
            end
        end
    end

    if panelOff then
        local wanted = nil
        -- A shut lid is fine with any other output (a virtual one too);
        -- "External only" needs a real monitor.
        if not closed then
            wanted = {}
            for _, name in ipairs(connected) do wanted[name] = true end
        end
        panelOffWhenCovered(wanted, applyGeneration, 0)
    end
end

-- Written on every load too, so DisplayMode.qml has a file to watch (and an
-- old-format state is carried into it).
if INTERNAL_PANEL then saveDisplayState(displayState) end
applyDisplays(true)

-- ---- workspace restore on the way back to "extend" ----
-- Every other mode takes outputs out of the layout, so Hyprland moves every
-- workspace they owned onto what's left; switching back to extend then leaves
-- them all there (plus whatever workspaces.lua's
-- monitor.added pool logic hands the returning outputs). So before leaving
-- extend, record per monitor which workspace was on screen and which workspaces it
-- owned, and put that back once the outputs have actually returned.
-- Persisted with the mode, so a config save (full Lua VM reset, see above)
-- in another mode doesn't lose it.

-- { [monitor name] = { active = id, owned = { id, ... } } }
local function snapshotWorkspaces()
    local snapshot = {}
    for _, m in ipairs(hl.get_monitors()) do
        snapshot[m.name] = { active = m.active_workspace and m.active_workspace.id or nil, owned = {} }
    end
    for _, ws in ipairs(hl.get_workspaces()) do
        -- Only real workspaces worth putting back: on screen or holding
        -- windows. Special (scratchpad) workspaces aren't per-monitor.
        if not ws.special and ws.id > 0 and ws.monitor and snapshot[ws.monitor.name]
            and (ws.visible or (ws.windows or 0) > 0) then
            table.insert(snapshot[ws.monitor.name].owned, ws.id)
        end
    end
    return snapshot
end

-- Outputs come back asynchronously after enableOutput(), and
-- can briefly report a 0x0 mode while renegotiating (see parseMonitorsConfig's
-- comment), so this polls until every saved output that's still configured is
-- back with a real mode -- giving up waiting after RESTORE_WAIT_TRIES and
-- restoring whatever is there, so an output unplugged meanwhile can't
-- block the rest.
local RESTORE_POLL_MS    = 250
local RESTORE_WAIT_TRIES = 20

local function restoreWorkspaces(snapshot, attempt)
    attempt = attempt or 0
    if attempt < RESTORE_WAIT_TRIES then
        local present = { [INTERNAL_PANEL] = not lidClosed() }
        for _, name in ipairs(connectedExternals()) do present[name] = true end
        for name in pairs(snapshot) do
            if present[name] then
                local m = hl.get_monitor(name)
                if not m or not m.width or m.width == 0 then
                    hl.timer(function() restoreWorkspaces(snapshot, attempt + 1) end,
                        { timeout = RESTORE_POLL_MS, type = "oneshot" })
                    return
                end
            end
        end
    end

    -- Ownership first, then what's on screen: moving a workspace that's
    -- currently shown somewhere would otherwise disturb a monitor that was
    -- already restored.
    for name, saved in pairs(snapshot) do
        if hl.get_monitor(name) then
            for _, id in ipairs(saved.owned or {}) do
                local ws = hl.get_workspace(tostring(id))
                if ws and ws.monitor and ws.monitor.name ~= name then
                    hl.dispatch(hl.dsp.workspace.move({ workspace = tostring(id), monitor = name }))
                end
            end
        end
    end
    for name, saved in pairs(snapshot) do
        local m = hl.get_monitor(name)
        -- Only if it still exists: a workspace emptied (and so recycled)
        -- meanwhile is left to workspaces.lua's pool logic instead of
        -- being recreated empty here.
        if m and saved.active and hl.get_workspace(tostring(saved.active)) then
            m:set_workspace(tostring(saved.active)) -- a bare selector string (or workspace object), not a table: see workspaces.lua
        end
    end
end

-- LTTPR link-training recovery: a monitor flapping (disconnect/reconnect)
-- through a dock or long/active DP cable -- see workspaces.lua's own
-- "monitor.added" comment for the amdgpu quirk behind this ("LTTPR count is
-- nonzero but invalid lane count reported" in dmesg) -- can renegotiate down
-- to a 0x0 or tiny fallback mode instead of what monitors.lua/applyDisplays
-- actually configured, and just stay there. Confirmed live (2026-09-14): a
-- plain hl.monitor() re-apply of the correct mode -- all a bare `hyprctl
-- reload` does, and all a plain re-apply does -- left DP-1/DP-2
-- wedged at 0x0 even across several reloads, but disabling the output and
-- re-enabling it with the same mode forced fresh DP link training and
-- recovered both to their real resolution. This automates that fix instead
-- of needing a manual hyprctl/Lua intervention (or a full reboot, which
-- doesn't even reliably clear it, hence the original bug report) every time
-- the dock flaps.
--
-- Skipped while mirroring or in "internal": hl.get_monitors() lists neither a
-- mirrored output nor a disabled one (see above), so there's nothing reliable
-- to check, and "internal" turned them off on purpose.
--
-- RETRAIN_SETTLE_MS gives Hyprland's own negotiation a moment to finish
-- unaided before checking -- hl.get_monitors() can transiently report 0x0
-- right after a reconnect even when it's about to land correctly on its own
-- (see parseMonitorsConfig's own comment on that same race above), so
-- checking immediately would misfire the retrain on every ordinary
-- reconnect, not just a genuinely wedged one.
local RETRAIN_SETTLE_MS = 1500

-- DISABLE_SETTLE_MS: the gap between disabling the output and re-enabling it
-- has to be real wall-clock time, not just two back-to-back hl.monitor()
-- calls in the same tick. Confirmed live (2026-09-16): calling
-- the re-apply immediately after disabling (0ms gap, what this used to
-- do) never once produced a working mode -- hyprland.log showed the same
-- "Disabling output DP-1" -> "DP-1 is disabled, releasing crtc" -> "Connector
-- DP-1 disconnected" -> reconnect -> disable again cycle repeating
-- indefinitely, with zero "Modesetting DP-1" lines across the whole session,
-- until it finally settled stuck disabled with no further hotplug to retry
-- it. Manually disabling via `hyprctl eval`, waiting ~5s, then re-enabling
-- with the explicit mode recovered it on the first try. Untested exactly how
-- short a gap still works -- 3s is a middle ground, not a measured minimum.
local DISABLE_SETTLE_MS = 3000

local function retrains()
    return displayState.mode == "extend" or displayState.mode == "external"
end

local function retrainIfWedged(name)
    if not retrains() then return end
    hl.timer(function()
        if not retrains() then return end -- changed while settling
        local m = hl.get_monitor(name)
        -- Not connected at all (undocked at config load/reload) is not
        -- "wedged" -- there's no link to retrain. Treating it as wedged used
        -- to disable an absent output, and since that disable is a persistent
        -- monitor rule while the re-enable below is just an hl.timer (which
        -- dies with the Lua VM on the next `hyprctl reload`, i.e. any config
        -- save), the disabled rule could outlive its re-enable -- confirmed
        -- live (2026-09-27): plugging the dock in later had DP-1/DP-2 each
        -- disabled the instant they connected, zero modesets, stuck off.
        -- A later plug-in is covered by the monitor.added hook below instead.
        if not m then return end
        local wedged = not m.width or m.width == 0 or not m.height or m.height == 0
        if not wedged then return end -- negotiated fine on its own

        hl.monitor({ output = name, disabled = true })
        hl.timer(function()
            applyDisplays(true)
        end, { timeout = DISABLE_SETTLE_MS, type = "oneshot" })
    end, { timeout = RETRAIN_SETTLE_MS, type = "oneshot" })
end

-- Covers a dock/monitor already connected at config load (the boot-time
-- case the original bug report hit) in addition to the monitor.added hook
-- below (any later flap, e.g. a dock power-cycle mid-session).
if INTERNAL_PANEL then
    for name in pairs(extendLayout) do
        if name ~= INTERNAL_PANEL then retrainIfWedged(name) end
    end
end

-- Monitors coming and going: re-decide once things have settled. A removal
-- waits longer, so a dock dropping and re-negotiating a link (see
-- workspaces.lua's FLICKER_GRACE_MS) doesn't end the mode.
local ADDED_SETTLE_MS   = 500
local REMOVED_SETTLE_MS = 4000

local function syncDisplaysIn(ms)
    hl.timer(function() applyDisplays(false) end, { timeout = ms, type = "oneshot" })
end

hl.on("monitor.added", function(mon)
    syncDisplaysIn(ADDED_SETTLE_MS)
    if INTERNAL_PANEL and extendLayout[mon.name] and mon.name ~= INTERNAL_PANEL then
        retrainIfWedged(mon.name)
    end
end)
hl.on("monitor.removed", function() syncDisplaysIn(REMOVED_SETTLE_MS) end)

local function popDisplayOsd(what)
    hl.exec_cmd("quickshell ipc call displaymode pop " .. what)
end

-- Global: quickshell calls it with `hyprctl eval`.
SichosDisplayMode = {}
function SichosDisplayMode.set(mode)
    if not MODES[mode] or not INTERNAL_PANEL then return end
    local connected = connectedExternals()
    if #connected == 0 then return popDisplayOsd("nomonitor") end
    -- Either would leave only a shut panel to look at.
    if lidClosed() and (mode == "internal" or mode == "mirror") then return popDisplayOsd("lid") end
    if mode == displayState.mode then return popDisplayOsd(mode) end

    local previous = displayState
    local workspaces = previous.workspaces
    -- Snapshot while every output is still in the layout.
    if previous.mode == "extend" then workspaces = snapshotWorkspaces() end
    displayState = { mode = mode }
    if mode ~= "extend" then displayState.workspaces = workspaces end
    saveDisplayState(displayState)
    applyDisplays(true)
    if mode == "extend" and workspaces then
        hl.timer(function() restoreWorkspaces(workspaces) end,
            { timeout = RESTORE_POLL_MS * 2, type = "oneshot" })
    end
    -- Transient OSD (DisplayModeOSD.qml), like the volume/brightness ones --
    -- there's no property or file for it to watch, so it's poked over IPC.
    popDisplayOsd(mode)
end

-- The menu; without quickshell the key still brings every screen back.
hl.bind(mainMod .. " + P", hl.dsp.exec_cmd(
    [[quickshell ipc call displaymenu toggle || hyprctl eval 'SichosDisplayMode.set("extend")']]))

hl.bind("switch:on:Lid Switch", function()
    local docked = INTERNAL_PANEL and #connectedExternals() > 0
    applyDisplays(false, true)
    if docked and lidCloseMode() == "sleep" then
        hl.exec_cmd("systemctl suspend")
    end
end, { locked = true })
-- Forced: it must bring the panel back even if nothing else changed.
hl.bind("switch:off:Lid Switch", function() applyDisplays(true, false) end, { locked = true })

-- locked so it also works from the hyprlock screen (same reasoning as the
-- playerctl bind above) -- hyprlock has no layout-switch bind of its own,
-- but it does listen for the compositor's XKB group-change event and
-- updates its $LAYOUT label / keystroke interpretation from that, so this
-- bind firing while locked is enough to drive it.
hl.bind(mainMod .. " + SPACE", hl.dsp.exec_cmd("hyprctl switchxkblayout current next"), { locked = true }) -- cycle keyboard layout
hl.bind(mainMod .. " + CTRL + SHIFT + R", hl.dsp.exec_cmd("pkill quickshell; quickshell & disown")) -- reload quickshell bar
hl.bind("CTRL + " .. mainMod .. " + I", hl.dsp.exec_cmd("hyprctl dispatch idleinhibit toggle")) -- toggle idle inhibitor
hl.bind(mainMod .. " + C", hl.dsp.exec_cmd("hyprpicker -a")) -- color picker, autocopies hex to clipboard
hl.bind(mainMod .. " + B", hl.dsp.exec_cmd("kitty --class btop -e btop")) -- resource monitor, floated/centered by window_rules.lua
hl.bind(mainMod .. " + SHIFT + B", hl.dsp.exec_cmd("quickshell ipc call bar toggleSolo")) -- show the bar only on the focused monitor / back to all (see ShellState.barSoloScreen)
hl.bind(mainMod .. " + N", hl.dsp.exec_cmd("quickshell ipc call controlcenter toggle")) -- Control Center on the focused monitor (QuickSettings.qml)
hl.bind(mainMod .. " + SHIFT + V", hl.dsp.exec_cmd("quickshell ipc call clipboard toggle")) -- clipboard history picker (quickshell ClipboardPicker.qml)
hl.bind(mainMod .. " + SHIFT + W", hl.dsp.exec_cmd("quickshell ipc call wallpaper toggle")) -- wallpaper gallery (WallpaperPicker.qml; ~/Pictures/Wallpapers)
hl.bind(mainMod .. " + PERIOD", hl.dsp.exec_cmd("quickshell ipc call emoji toggle")) -- emoji picker (EmojiPicker.qml; types + copies the pick), same key as Windows

-- Screenshots (HyprQuickFrame: https://github.com/Ronin-CK/HyprQuickFrame)
-- -p (explicit path), not -c (named config): our own quickshell config
-- already has a top-level ~/.config/quickshell/shell.qml, and quickshell's
-- own docs say a top-level shell.qml gets registered as the "default"
-- config and disables scanning ANY subdirectories for named configs — -c
-- HyprQuickFrame would never resolve while that file exists. -p bypasses
-- that lookup entirely and just loads the given path directly.
local hqfPath = "$HOME/.config/quickshell/HyprQuickFrame"
-- Through screen-record.py without-ui: while a recording runs, its pill,
-- frame and card are no_screen_share (kept out of the video), which any
-- screencopy -- HyprQuickFrame's live view and its grim -- paints as black
-- boxes; it hides them for the screenshot. Without a recording it just execs.
local hqfRun = "$HOME/.config/quickshell/scripts/screen-record.py without-ui "
hl.bind("Print",         hl.dsp.exec_cmd(hqfRun .. "quickshell -p " .. hqfPath .. " -n")) -- decides region/window/save/copy on the fly
hl.bind("SHIFT + Print", hl.dsp.exec_cmd(hqfRun .. "env HQF_MODE=window quickshell -p " .. hqfPath .. " -n"))
hl.bind("CTRL + Print",  hl.dsp.exec_cmd(hqfRun .. "env HQF_ACTION=temp quickshell -p " .. hqfPath .. " -n")) -- clipboard-only
-- Text grab: drag a region, its text (tesseract OCR) goes to the clipboard.
-- Same key as Windows' Text Extractor.
hl.bind(mainMod .. " + SHIFT + T", hl.dsp.exec_cmd("$HOME/.config/quickshell/scripts/text-grab.py"))
-- Screen Recording (gpu-screen-recorder in a detached supervisor -- see the
-- script's header; the bar's red indicator, Control Center tile and
-- launcher call it too). SUPER+R: record the screen under the pointer at
-- once with the saved settings. SUPER+SHIFT+R: the recording bar idle with
-- those settings first, then Record turns it into the status
-- (RecordingControls.qml; changes there are saved).
-- Either again stops it.
hl.bind(mainMod .. " + R", hl.dsp.exec_cmd("$HOME/.config/quickshell/scripts/screen-record.py toggle --here"))
hl.bind(mainMod .. " + SHIFT + R", hl.dsp.exec_cmd("$HOME/.config/quickshell/scripts/screen-record.py options"))

-- Dictation (local Whisper in a detached daemon -- see the script's header):
-- hold SUPER+H, speak, let go and the text is typed into the focused window;
-- a quick tap instead starts it, and another tap stops it. Same key as
-- Windows' voice typing. The script decides hold vs tap from the two halves.
-- Telling when the key comes up is the hard part (all checked with a
-- uinput keyboard): a "SUPER + H" release bind -- or a bare H / Super_L one
-- with ignore_mods -- never fires when SUPER comes up before H; it kept
-- listening. Key repeat does stop at the first of the two releases, either
-- order. So the press bind repeats, and each repeat re-arms a timer; when
-- the repeats stop, the key is up. The H release bind below is only for
-- speed in the usual order (H first): it fires at once, while the timer
-- needs the repeat delay to pass. Either one ends it, once.
local dictation = "$HOME/.config/quickshell/scripts/dictation.py "
local dictationHeld = false
local dictationTimer = nil
local dictationRelease
local function dictationUp()
    if not dictationHeld then return end
    dictationHeld = false
    dictationRelease:set_enabled(false)
    if dictationTimer then dictationTimer:set_enabled(false) end
    hl.exec_cmd(dictation .. "release")
end
dictationRelease = hl.bind("H", dictationUp, { release = true, ignore_mods = true, non_consuming = true })
dictationRelease:set_enabled(false)
hl.bind(mainMod .. " + H", function()
    local timeout
    if not dictationHeld then
        dictationHeld = true
        dictationRelease:set_enabled(true)
        hl.exec_cmd(dictation .. "press")
        -- The first repeat comes after repeat_delay (keyboard.json, 600 by
        -- default), the rest every 1000/repeat_rate ms.
        timeout = (tonumber(hl.get_config("input.repeat_delay")) or 600) + 200
    else
        timeout = math.floor(3000 / math.max(tonumber(hl.get_config("input.repeat_rate")) or 25, 1)) + 80
    end
    if dictationTimer then dictationTimer:set_enabled(false) end
    dictationTimer = hl.timer(dictationUp, { timeout = timeout, type = "oneshot" })
end, { repeating = true })

-- Move focus with mainMod + arrow keys
hl.bind(mainMod .. " + left",  hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + right", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + up",    hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + down",  hl.dsp.focus({ direction = "down" }))

-- Swap active window with adjacent window with mainMod + SHIFT + arrow keys
hl.bind(mainMod .. " + SHIFT + left",  hl.dsp.window.swap({ direction = "left" }))
hl.bind(mainMod .. " + SHIFT + right", hl.dsp.window.swap({ direction = "right" }))
hl.bind(mainMod .. " + SHIFT + up",    hl.dsp.window.swap({ direction = "up" }))
hl.bind(mainMod .. " + SHIFT + down",  hl.dsp.window.swap({ direction = "down" }))

-- Switch workspaces with mainMod + [1-9, 0], move windows with mainMod +
-- SHIFT(+ALT) + [1-9, 0]: see workspaces.lua, which owns these binds now
-- (dynamic workspace pool -- workspaces.md).

-- Workspace navigation
hl.bind(mainMod .. " + TAB",          hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + SHIFT + TAB",  hl.dsp.focus({ workspace = "e-1" }))
hl.bind(mainMod .. " + CTRL + TAB",   hl.dsp.focus({ workspace = "previous" }))

-- Move current workspace to adjacent monitor
hl.bind(mainMod .. " + SHIFT + ALT + left",  hl.dsp.workspace.move({ monitor = "l" }))
hl.bind(mainMod .. " + SHIFT + ALT + right", hl.dsp.workspace.move({ monitor = "r" }))
hl.bind(mainMod .. " + SHIFT + ALT + up",    hl.dsp.workspace.move({ monitor = "u" }))
hl.bind(mainMod .. " + SHIFT + ALT + down",  hl.dsp.workspace.move({ monitor = "d" }))

-- Move the active window to the monitor in that direction, onto whatever
-- workspace that monitor shows. SUPER+SHIFT+arrows is a swap, and at a
-- monitor edge it trades places with the window across the edge; this lands
-- the window in the other screen's layout as one more tile instead, and
-- focus follows it. hl.window.move has no monitor argument (its error lists
-- direction / x+y / workspace / groups only), so the neighbour is picked by
-- geometry: the nearest enabled monitor lying wholly to that side,
-- preferring one that overlaps on the other axis (L-shaped layouts).
local function moveWindowToMonitor(dir)
    local cur = hl.get_active_monitor()
    if not cur then return end
    local best, bestScore
    for _, m in ipairs(hl.get_monitors()) do
        local ws = m.active_workspace
        if m.name ~= cur.name and m.enabled ~= false and ws and (m.width or 0) > 0 then
            local gap, overlaps
            if dir == "l" or dir == "r" then
                gap = dir == "l" and (cur.x - (m.x + m.width)) or (m.x - (cur.x + cur.width))
                overlaps = m.y < cur.y + cur.height and cur.y < m.y + m.height
            else
                gap = dir == "u" and (cur.y - (m.y + m.height)) or (m.y - (cur.y + cur.height))
                overlaps = m.x < cur.x + cur.width and cur.x < m.x + m.width
            end
            if gap >= 0 then
                local score = gap + (overlaps and 0 or 1e6)
                if not bestScore or score < bestScore then best, bestScore = m, score end
            end
        end
    end
    if best then
        hl.dispatch(hl.dsp.window.move({ workspace = tostring(best.active_workspace.id) }))
    end
end
hl.bind(mainMod .. " + CTRL + left",  function() moveWindowToMonitor("l") end)
hl.bind(mainMod .. " + CTRL + right", function() moveWindowToMonitor("r") end)
hl.bind(mainMod .. " + CTRL + up",    function() moveWindowToMonitor("u") end)
hl.bind(mainMod .. " + CTRL + down",  function() moveWindowToMonitor("d") end)

-- Focus next / previous monitor
hl.bind("CTRL + ALT + TAB",           hl.dsp.focus({ monitor = "+1" }))
hl.bind("CTRL + ALT + SHIFT + TAB",   hl.dsp.focus({ monitor = "-1" }))

-- Example special workspace (scratchpad)
hl.bind(mainMod .. " + A",         hl.dsp.workspace.toggle_special("A"))
hl.bind(mainMod .. " + SHIFT + A", hl.dsp.window.move({ workspace = "special:A" }))
hl.bind(mainMod .. " + S",         hl.dsp.workspace.toggle_special("S"))
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.window.move({ workspace = "special:S" }))
hl.bind(mainMod .. " + SHIFT + M", hl.dsp.exec_cmd("quickshell ipc call shazam toggle")) -- Music Search (quickshell Shazam.qml)
hl.bind(mainMod .. " + D",         hl.dsp.workspace.toggle_special("D"))
hl.bind(mainMod .. " + SHIFT + D", hl.dsp.window.move({ workspace = "special:D" }))

-- Scroll through existing workspaces with mainMod + scroll
hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }))

-- Move/resize windows with mainMod + LMB/RMB and dragging -- except the
-- phone mirror (quickshell's PhoneMirror, a scrcpy window docked by
-- quickshell/scripts/phone-mirror.sh): its controls card and collapse tab
-- are quickshell surfaces lined up with the docked position, so dragging
-- it off would leave them behind. Hyprland has no "no_move" window prop
-- (checked its rule-field strings), hence the hit test here.
local function phoneMirrorUnderCursor()
    local p = hl.get_cursor_pos()
    if not p then return false end
    for _, w in ipairs(hl.get_windows({ class = "scrcpy" })) do
        if w.title == "SichOS Phone"
            and p.x >= w.at.x and p.x < w.at.x + w.size.x
            and p.y >= w.at.y and p.y < w.at.y + w.size.y then
            return true
        end
    end
    return false
end
hl.bind(mainMod .. " + mouse:272", function()
    if not phoneMirrorUnderCursor() then hl.dispatch(hl.dsp.window.drag()) end
end, { mouse = true })
hl.bind(mainMod .. " + mouse:273", function()
    if not phoneMirrorUnderCursor() then hl.dispatch(hl.dsp.window.resize()) end
end, { mouse = true })

-- Laptop multimedia keys for volume and LCD brightness
-- Power key -> quickshell's power menu (PowerMenu.qml). Only reaches
-- Hyprland because autostart.lua holds a logind handle-power-key inhibitor;
-- without it logind powers off on its own (HandlePowerKey=poweroff
-- default) and this never fires. If quickshell isn't running the ipc call
-- fails, so the key still does something useful: hyprshutdown's own dialog.
hl.bind("XF86PowerOff", hl.dsp.exec_cmd("quickshell ipc call power toggle || hyprshutdown"))

hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ 0 && wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),      { locked = true, repeating = true })
hl.bind("XF86AudioMute",        hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),     { locked = true, repeating = true })
hl.bind("XF86AudioMicMute",     hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),   { locked = true, repeating = true })
-- Brightness goes through the shell (GameFocus.stepBacklight): while Game
-- Focus dims the panel through its backlight, a key steps the level the user
-- sees, not the lowered real one. brightnessctl directly if quickshell is down.
hl.bind("XF86MonBrightnessUp",  hl.dsp.exec_cmd("quickshell ipc call backlight step 5 || brightnessctl -n2 set 5%+"),   { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown",hl.dsp.exec_cmd("quickshell ipc call backlight step -5 || brightnessctl -n2 set 5%-"),  { locked = true, repeating = true })

-- Requires playerctl
hl.bind("XF86AudioNext",  hl.dsp.exec_cmd("playerctl next"),       { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPlay",  hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPrev",  hl.dsp.exec_cmd("playerctl previous"),   { locked = true })
