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
-- (quickshell/modules/LidSettings.qml, ~/.config/quickshell/lid-close.json):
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

local function otherMonitorActive(panel)
    for _, m in ipairs(hl.get_monitors()) do
        if m.name ~= panel then
            return true
        end
    end
    return false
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

-- Returns whether it turned the panel off (i.e. we're docked).
local function panelOffIfDocked()
    local panel = internalPanel()
    if panel and otherMonitorActive(panel) then
        hl.monitor({ output = panel, disabled = true })
        return true
    end
    return false
end

hl.bind("switch:on:Lid Switch", function()
    if panelOffIfDocked() and lidCloseMode() == "sleep" then
        hl.exec_cmd("systemctl suspend")
    end
end, { locked = true })
hl.bind("switch:off:Lid Switch", function()
    local panel = internalPanel()
    if panel then
        hl.monitor({ output = panel, disabled = false })
    end
end, { locked = true })

-- The lid can be shut without a switch event to go with it: a config reload
-- resets monitor rules (turning a panel the lid hid back on), and Hyprland
-- may start, or a monitor be plugged in, with the lid already closed.
if lidClosed() then
    panelOffIfDocked()
end
hl.on("monitor.added", function()
    if lidClosed() then
        panelOffIfDocked()
    end
end)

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
hl.bind(mainMod .. " + Q", hl.dsp.exec_cmd("quickshell ipc call launcher toggleFull")) -- quickshell launcher: Suggested (searches everything)
hl.bind(mainMod .. " + I", hl.dsp.exec_cmd("quickshell ipc call settings toggle")) -- Settings app (quickshell SettingsWindow.qml)
hl.bind(mainMod .. " + SHIFT + Q", hl.dsp.exec_cmd("quickshell ipc call launcher toggleApps")) -- quickshell launcher: straight into Apps
hl.bind(mainMod .. " + SHIFT + H", hl.dsp.exec_cmd("quickshell ipc call hdr toggle")) -- toggle HDR (only on monitors picked in the bar's HDR popup, see HdrSettings.qml)
hl.bind(mainMod .. " + X", hl.dsp.exec_cmd("quickshell ipc call phone toggle")) -- phone mirror: open, then hide/show (quickshell PhoneMirrorState.qml)
hl.bind(mainMod .. " + SHIFT + X", hl.dsp.exec_cmd("quickshell ipc call phone close")) -- phone mirror: disconnect
hl.bind(mainMod .. " + SHIFT + P", hl.dsp.window.pseudo()) -- moved off SUPER+P to free it for the mirror/extend toggle below
hl.bind(mainMod .. " + J", hl.dsp.layout("togglesplit"))    -- dwindle only

-- SUPER + P: mirror/extend toggle for every currently-connected monitor
-- other than the internal panel (or, on a desktop with no panel, other than
-- the first monitor Hyprland reports) -- the same "quickly project to a
-- screen" action Windows binds to Win+P. The physical Fn+F7 key sends the
-- XF86DisplayToggle keysym for that exact same Windows feature (see the git
-- history for this file's own investigation of that key), but isn't bound
-- here too: it fires a real SUPER keydown as part of its own hardware chord
-- (confirmed live via `libinput debug-events`), so wiring both triggers to
-- one dispatcher risked them racing each other -- SUPER+P alone is enough.
--
-- Snapshotted once at config load, after monitors.lua (required before this
-- file, see hyprland.lua) has already applied this machine's real layout --
-- restoring from this rather than Hyprland's generic "auto" placement keeps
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

-- The state file holds { mirror = bool, workspaces = snapshot-or-nil } (see
-- snapshotWorkspaces() below for the snapshot). Older versions of this file
-- wrote a bare boolean, still accepted.
local function loadDisplayState()
    local chunk = loadfile(STATE_FILE)
    local ok, result = false, nil
    if chunk then ok, result = pcall(chunk) end
    if ok and type(result) == "boolean" then return { mirror = result } end
    if ok and type(result) == "table" then return result end
    return { mirror = false }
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
end

-- Reads each output's configured mode/position straight out of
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
            local mode = line:match('mode%s*=%s*"([^"]*)"')
            if mode then
                layout[current] = layout[current] or {}
                layout[current].mode = mode
            end
            local position = line:match('position%s*=%s*"([^"]*)"')
            if position then
                layout[current] = layout[current] or {}
                layout[current].position = position
            end
        end
    end
    f:close()
    return layout
end

local extendLayout = parseMonitorsConfig()

-- hl.get_monitors() hides a monitor entirely once it's mirroring another --
-- confirmed live: with DP-1/DP-2 both set to `mirror = "eDP-1"`,
-- hl.get_monitors() returned only eDP-1, the same way `hyprctl monitors`
-- (without "all") hides a mirrored monitor on the CLI side. Two attempts to
-- work around that live-query problem (a growing "known monitors" set, then
-- a version that re-merged on every call) both still ultimately depended on
-- hl.get_monitors() at some point and both still broke: debug logging
-- (temporarily added directly into this function, since `hyprctl eval`
-- turned out to run in its own separate Lua context and couldn't be trusted
-- to reflect what the real running config actually saw) proved live that a
-- single `hyprctl reload` runs this *entire file* through twice, with
-- monitors.lua also re-running each time (both required in hyprland.lua's
-- fixed order) -- pass 1 saw all three monitors and correctly mirrored
-- DP-1/DP-2, but pass 2 landed mid-transition and hl.get_monitors() reported
-- only eDP-1 at that exact instant, so pass 2's own mirror application did
-- nothing while pass 2's monitors.lua had *already* forced plain extend --
-- leaving that as the final result regardless of what pass 1 did or what
-- state was saved.
--
-- Fix: stop asking Hyprland's live monitor state entirely for "which
-- outputs exist" -- extendLayout (parsed from monitors.lua's own text
-- above) is already the authoritative, deterministic list of this machine's
-- configured external outputs, unaffected by mirror-hiding or by which pass
-- of a double reload this happens to be. The only other thing needed is the
-- internal panel's name, which INTERNAL_PANEL already determined once via
-- connector-prefix matching (eDP/LVDS/DSI never get mirrored themselves, so
-- it isn't subject to this same hiding problem). A desktop with no
-- INTERNAL_PANEL and no monitors.lua entries just makes this bind a no-op --
-- "mirror to the laptop panel" doesn't have a meaningful desktop equivalent
-- anyway.
local function otherOutputNames()
    local names = {}
    for name in pairs(extendLayout) do
        if name ~= INTERNAL_PANEL then table.insert(names, name) end
    end
    return names
end

-- Applies (rather than merely records) the given mode to every configured
-- external output -- shared by the keybind below and the force-apply-on-load
-- call right after it, so a saved "mirror" state gets put back onto the
-- actual displays the moment this file runs again, rather than trusting
-- monitors.lua's unconditional extend (already applied by the time this
-- file loads, see hyprland.lua's require order) to have been what the user
-- last chose.
local function applyDisplayMode(active)
    if not INTERNAL_PANEL then return end
    for _, name in ipairs(otherOutputNames()) do
        if active then
            -- `disabled = false` is explicit, not just the implicit default,
            -- for the same reason `mirror = "none"` below is explicit rather
            -- than omitted -- retrainIfWedged() below disables an output
            -- before calling back into this function to recover it, and if
            -- `disabled` turns out to be as sticky as `mirror` already is
            -- (unconfirmed either way, but cheap to guard against), leaving
            -- this field out would strand that output permanently off.
            hl.monitor({ output = name, mirror = INTERNAL_PANEL, disabled = false })
        else
            -- `mirror` is sticky -- confirmed live that a later hl.monitor()
            -- call for the same output with no `mirror` field at all does
            -- NOT clear a previously-set one, it just stays mirrored
            -- forever. "none" is the explicit clear (also confirmed live).
            local saved = extendLayout[name]
            hl.monitor({
                output = name,
                mirror = "none",
                mode = saved.mode,
                position = saved.position,
                disabled = false,
            })
        end
    end
end

local displayState = loadDisplayState()
local mirrorActive = displayState.mirror == true
applyDisplayMode(mirrorActive)

-- ---- workspace restore across mirror -> extend ----
-- Mirroring takes the external outputs out of the layout, so Hyprland moves
-- every workspace they owned onto the remaining panel; switching back to
-- extend then leaves them all there (plus whatever workspaces.lua's
-- monitor.added pool logic hands the returning outputs). So before mirroring,
-- record per monitor which workspace was on screen and which workspaces it
-- owned, and put that back once the outputs have actually returned.
-- Persisted with the mirror flag, so a config save (full Lua VM reset, see
-- above) while mirrored doesn't lose it.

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

-- Outputs come back asynchronously after hl.monitor({ mirror = "none" }), and
-- can briefly report a 0x0 mode while renegotiating (see parseMonitorsConfig's
-- comment), so this polls until every saved output that's still configured is
-- back with a real mode -- giving up waiting after RESTORE_WAIT_TRIES and
-- restoring whatever is there, so an output unplugged while mirrored can't
-- block the rest.
local RESTORE_POLL_MS    = 250
local RESTORE_WAIT_TRIES = 20

local function restoreWorkspaces(snapshot, attempt)
    attempt = attempt or 0
    if attempt < RESTORE_WAIT_TRIES then
        for name in pairs(snapshot) do
            if extendLayout[name] or name == INTERNAL_PANEL then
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
        -- while mirrored is left to workspaces.lua's pool logic instead of
        -- being recreated empty here.
        if m and saved.active and hl.get_workspace(tostring(saved.active)) then
            m:set_workspace({ workspace = tostring(saved.active) })
        end
    end
end

-- LTTPR link-training recovery: a monitor flapping (disconnect/reconnect)
-- through a dock or long/active DP cable -- see workspaces.lua's own
-- "monitor.added" comment for the amdgpu quirk behind this ("LTTPR count is
-- nonzero but invalid lane count reported" in dmesg) -- can renegotiate down
-- to a 0x0 or tiny fallback mode instead of what monitors.lua/applyDisplayMode
-- actually configured, and just stay there. Confirmed live (2026-09-14): a
-- plain hl.monitor() re-apply of the correct mode -- all a bare `hyprctl
-- reload` does, and all applyDisplayMode() itself does -- left DP-1/DP-2
-- wedged at 0x0 even across several reloads, but disabling the output and
-- re-enabling it with the same mode forced fresh DP link training and
-- recovered both to their real resolution. This automates that fix instead
-- of needing a manual hyprctl/Lua intervention (or a full reboot, which
-- doesn't even reliably clear it, hence the original bug report) every time
-- the dock flaps.
--
-- Skipped entirely while mirroring: hl.get_monitors() hides a mirrored
-- output from its results (see the big comment on otherOutputNames() above),
-- so a 0x0-looking read while mirrorActive is true can't be told apart from
-- "just mirroring" -- there's nothing reliable to check.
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
-- applyDisplayMode() immediately after disabling (0ms gap, what this used to
-- do) never once produced a working mode -- hyprland.log showed the same
-- "Disabling output DP-1" -> "DP-1 is disabled, releasing crtc" -> "Connector
-- DP-1 disconnected" -> reconnect -> disable again cycle repeating
-- indefinitely, with zero "Modesetting DP-1" lines across the whole session,
-- until it finally settled stuck disabled with no further hotplug to retry
-- it. Manually disabling via `hyprctl eval`, waiting ~5s, then re-enabling
-- with the explicit mode recovered it on the first try. Untested exactly how
-- short a gap still works -- 3s is a middle ground, not a measured minimum.
local DISABLE_SETTLE_MS = 3000

local function retrainIfWedged(name)
    if mirrorActive then return end
    hl.timer(function()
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
            applyDisplayMode(mirrorActive)
        end, { timeout = DISABLE_SETTLE_MS, type = "oneshot" })
    end, { timeout = RETRAIN_SETTLE_MS, type = "oneshot" })
end

-- Covers a dock/monitor already connected at config load (the boot-time
-- case the original bug report hit) in addition to the monitor.added hook
-- below (any later flap, e.g. a dock power-cycle mid-session).
for _, name in ipairs(otherOutputNames()) do
    retrainIfWedged(name)
end

hl.on("monitor.added", function(mon)
    if not extendLayout[mon.name] or mon.name == INTERNAL_PANEL then return end
    retrainIfWedged(mon.name)
end)

hl.bind(mainMod .. " + P", function()
    if not INTERNAL_PANEL then return end
    if #otherOutputNames() == 0 then return end -- nothing to mirror/extend (undocked)

    mirrorActive = not mirrorActive
    if mirrorActive then
        -- Snapshot while every output is still in the layout.
        displayState = { mirror = true, workspaces = snapshotWorkspaces() }
        saveDisplayState(displayState)
        applyDisplayMode(true)
    else
        local snapshot = displayState.workspaces
        displayState = { mirror = false }
        saveDisplayState(displayState)
        applyDisplayMode(false)
        if snapshot then
            hl.timer(function() restoreWorkspaces(snapshot) end,
                { timeout = RESTORE_POLL_MS * 2, type = "oneshot" })
        end
    end

    -- Windows-11-style transient OSD (DisplayModeOSD.qml), same as the
    -- volume/backlight ones -- there's no PipeWire property or sysfs file to
    -- watch reactively for this, so it's poked directly over IPC instead.
    hl.exec_cmd("quickshell ipc call displaymode pop " .. (mirrorActive and "mirror" or "extend"))
end)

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
hl.bind("Print",         hl.dsp.exec_cmd("quickshell -p " .. hqfPath .. " -n")) -- decides region/window/save/copy on the fly
hl.bind("SHIFT + Print", hl.dsp.exec_cmd("env HQF_MODE=window quickshell -p " .. hqfPath .. " -n"))
hl.bind("CTRL + Print",  hl.dsp.exec_cmd("env HQF_ACTION=temp quickshell -p " .. hqfPath .. " -n")) -- clipboard-only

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
hl.bind("XF86MonBrightnessUp",  hl.dsp.exec_cmd("brightnessctl -n2 set 5%+"),                      { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown",hl.dsp.exec_cmd("brightnessctl -n2 set 5%-"),                      { locked = true, repeating = true })

-- Requires playerctl
hl.bind("XF86AudioNext",  hl.dsp.exec_cmd("playerctl next"),       { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPlay",  hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPrev",  hl.dsp.exec_cmd("playerctl previous"),   { locked = true })
