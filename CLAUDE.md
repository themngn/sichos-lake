# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

"SichOS" — a personal Hyprland desktop configuration for Fedora, deployed by `install.sh`. It is not
an application with a build step; it's config files (Lua for Hyprland, QML for the status bar/launcher,
Python/bash scripts) that get copied verbatim to `~/.config/...` and read live by running daemons.
There is no compiler, package manager, or test suite — "testing a change" means deploying it and
watching the real Hyprland/quickshell session react.

**This machine is the reference dev/test environment for this repo, not just a checkout of it.** The
distro is actively developed here: the running `~/.config/hypr`, `~/.config/quickshell`, etc. on this box
*are* the live proving ground for `sichos-lake`. A config change is only done when it exists in both
places — the repo file (what `install.sh` ships to every future machine) and the deployed file under
`$HOME` (what's actually running right now). Concretely:

- The deployed copies are **plain files, not symlinks** (`install_file()` in `install.sh` just `cp`s), so
  they don't stay in sync automatically and can silently drift. `monitors.lua` is the one file expected
  to differ permanently — it's genuinely per-machine (actual connected monitor names/positions), so the
  repo's copy is just a template, not something to reconcile. Before trusting any other file, diff it
  against the other copy rather than assuming they match.
- **`install.sh` and `sichos-setup.sh` are for the first install of a machine only** (packages, COPRs,
  sudo/system steps, interactive choices) — don't re-run them to pick up config changes. `UPDATING.md`
  is the user-facing description of everything below (update flow, live testing, version switching,
  system files, the Version tile) — keep it in step when `update.sh`'s behaviour changes. Updates go
  through `update.sh`, run automatically by the git hooks in `githooks/` (enabled by `git config
  core.hooksPath githooks`; `install.sh` sets it): after every commit, amend, pull/merge, rebase and
  branch switch in the main checkout it deploys whatever changed since the last deployed commit
  (`~/.local/state/sichos/deployed-rev`). It never overwrites a deployed file with local edits (the new
  version is parked under `~/.local/state/sichos/update-conflicts/` instead), removes files deleted
  from the repo only if unmodified, and carries over `install.sh`'s per-machine `--alt`/`--vm`/browser
  edits plus settings the UI stores inside deployed files (kitty's `background_opacity`,
  `hyprsunset.conf` times, `hypridle.conf` listeners). System files (SDDM, Plymouth, polkit,
  kernel-install, firewalld, root's zsh, removing `RETIRED_PACKAGES` such as the
  retired `sichos-gamepad` controller daemon) and packages need sudo, so a hook only says
  so (in the session: a notification whose Install button opens kitty running `./update.sh system`,
  once per distinct pending set, `~/.local/state/sichos/system-offered`): `./update.sh system` applies them, same rules, tracked in `system-rev`, with install.sh's
  follow-ups (initramfs rebuild, boot-entry retitle, firewalld reload). `./update.sh switch <rev>`
  deploys any commit/tag/branch without a checkout and pins it (hooks stop following HEAD), `back` /
  `latest` / `list` / `status` — see its header. Not run from `git worktree`s or mid-`git bisect` (it catches up after `bisect reset`), so working in one
  doesn't touch the live config; `git config sichos.autodeploy false` turns the hooks off.
  **`update.sh` is the only place that maps repo paths to deployed paths** — `install.sh` deploys
  every user config through `update.sh install` (desktop-overrides excepted: each depends on its app
  being selected). A new config file under an already-mapped directory needs nothing; a new location
  needs a `dest_for` (or `sys_dest_for`, plus the matching `install.sh` system step) case, and a new
  deploy-time patch or UI-written setting needs a `patch_like_deployed` case, or every update after it
  shows up as a "local edit". The Control Center's Version tile (`SichosVersion.qml`) shows the deployed
  commit from `update.sh info` (one JSON line; the checkout's path is recorded in
  `~/.local/state/sichos/repo`), re-read when update.sh pokes its `sichosversion` IPC target after a
  deploy and every 30s while the Control Center is open. Test changes to it with `SICHOS_SYSROOT`/`SICHOS_SUDO` and a sandbox
  `HOME` *and* `XDG_STATE_HOME` (set on this machine, so overriding `HOME` alone writes the real state).
- **Packages are target state, not diffs**: `packages.txt` (dnf) + `sichos-packages.txt` (COPRs,
  Flatpak remote/apps, system/user services, `@when flatpak|btrfs` sections; kinds in its header) are
  compared against the machine (`pkg_missing` in `update.sh`: one `rpm -q --whatprovides`, the COPR
  repo files, `flatpak list`, `systemctl is-enabled`), and `system` / `packages` install whatever's
  missing; nothing leaves for being dropped from a list. `install.sh` installs from the same lists
  (`update.sh packages`), so an every-machine package goes in a list, never as a new `install.sh`
  step; per-machine choices and multi-step installs (patched cage, RPM Fusion, snapper config,
  Flatpak overrides, best-effort satty/preload) stay in `install.sh`.
- `install.sh` only ever copies forward — it never deletes a deployed file whose repo source was removed
  or renamed (`update.sh` does, for removals after the install). Don't treat a file's presence under
  `$HOME` as proof it's still part of the current config — check the repo first.
- Practical workflow for a config edit: change it in the repo, then `./update.sh try [path]` to deploy
  the uncommitted change live (it orders new files/`Theme.qml` first and checks quickshell's reload;
  `./update.sh undo` drops it again) — committing deploys it too, via the hooks. A plain `cp` to the
  deployed path also works but looks like a local edit to `update.sh`. Hyprland/quickshell both
  hot-reload on save, so this is the fast path to actually seeing the change, not an extra chore.
  Conversely, if a fix gets hand-tested by editing the deployed file directly first, port it back into the
  repo before considering the task done — a fix that only exists under `$HOME` is invisible to
  `install.sh` and will be lost/overwritten on the next deploy or reinstall.
- Repo path → deployed path is implemented in `update.sh`'s `dest_for`/`sys_dest_for`: a flat mapping
  (`hypr/` → `~/.config/hypr/`, top level only -- files in a `hypr/` subdirectory are never deployed;
  `quickshell/` → `~/.config/quickshell/`; `kitty/`, `qt6ct/`, `fastfetch/`, `fontconfig/`, `nvim/` → their
  `~/.config` dirs; `applications/` and `desktop-overrides/` → `~/.local/share/applications/`) except
  `zsh/` (`~/.zshrc`, `~/.zsh_plugins.txt`, `~/.config/prompt.toml`) and the system files under `/etc`
  and `/usr/share`. The full list, each system file's destination, and why antidote/oh-my-posh are
  installed by hand: [docs/deployment.md](docs/deployment.md).

`TODO.md` tracks known workarounds that aren't real fixes (e.g. the bar going opaque under HDR) — check
it before "fixing" something that looks odd but is deliberately worked around. The longer feature
write-ups live in `docs/` (linked from "Architecture" below; not deployed anywhere): read the one for the
area you're changing, and keep it in step with the code the same way as this file.

## Deploying / testing changes

- When hand-deploying several quickshell files at once, its hot-reload can fire mid-copy and fail on a
  half-copied tree (e.g. `X is not a type` for a file that hasn't landed yet). Check the log
  (`quickshell log "$(ls -t /run/user/$(id -u)/quickshell/by-id/*/log.qslog | head -1)"`) for
  "Configuration Loaded", and `quickshell ipc call shell reload` to reload again if it failed —
  `touch`ing `shell.qml` does **not** reload (the watcher reacts to content changes only; checked live).
  When a change adds new `Theme.qml` tokens, copy `Theme.qml` *first*: a reload that picks up the
  modules before the new Theme floods the log with `Unable to assign [undefined]` warnings. Only the
  output after the last "Reloading configuration..." line reflects the current files.

- **Measuring/inspecting UI offline.** A throwaway QML file can be run as its own quickshell instance
  (`timeout 10 quickshell -p /path/to/test.qml`) alongside the live one — keep it in the scratchpad, not
  the repo. Gotchas: `console.log` output doesn't show, use `console.warn`; a `Repeater` directly under
  `ShellRoot` creates nothing (it needs an Item parent), so wrap content in a `FloatingWindow`; render,
  then `item.grabToImage(r => { r.saveToFile(...); Qt.quit() })` from a `Timer`, and analyze the PNG with
  `magick ... -threshold 25% -trim -format "%@" info:` to get real pixel bounds (this is how
  `HeaderIcon`'s `_measured` table was produced: glyph at pixelSize 100, pen origin at a known x, baseline
  at `y + baselineOffset` = y+102 for JetBrainsMono Nerd Font Mono). Nerd Font codepoints above U+FFFF
  can be written as `"\u{f0590}"` in QML strings. Run such shell loops under `bash`, not the default zsh
  — zsh doesn't word-split unquoted `$VAR`, so `for c in $LIST` silently iterates once.
- **Screenshotting a real bar popup** without hovering: there's no IPC to open one, so temporarily add an
  `IpcHandler { target: "dbgpopup"; function open(id: string, screen: string): void { root.activePopup =
  id; root.activePopupScreen = screen } }` to the *deployed* `ShellState.qml` only, then
  `quickshell ipc call dbgpopup open bluetooth DP-2` + `grim -g "x,y wxh" out.png` (popup ids are the
  modules' `popupId` strings: hdr, ai-model-usage, idle, gamefocus, mic, bluetooth, display,
  system-update, sunset, privacy (the mic/camera/screen in-use pill), workspaces (the layout chip's map card), quicksettings (= the Controls card) and its pages qs-*, and the split hub's cards hub-today, hub-weather, hub-notifications, hub-media). An IPC-opened hover popup with no
  pointer over it closes after ~300ms (the hover close check), so grab within ~0.25s; the Control Center
  doesn't (it closes only on a click outside). Restore the deployed file from the repo afterwards and confirm with
  `quickshell ipc show` that `dbgpopup` is gone.
- `./install.sh` — first install only (see above): packages, repos, services and system steps, with
  every user config deployed by `update.sh install` (backs up any differing existing file as
  `<name>.bak`, records HEAD as deployed); ends by enabling the auto-update hooks and recording the
  system files' version. Needs a git checkout. System-level steps (packages,
  Plymouth, SDDM) run via `sudo` and prompt for a password. Flags: `--vm` (force software rendering
  for VM guests), `--alt` (SUPER → ALT as main modifier). Numerous `SKIP_*`/`SICHOS_*` env vars control
  optional steps (Flatpak apps, Telegram/Discord/Steam/Lutris/LibreOffice, git identity, SSH key/server,
  hostname/timezone/locale) — see the header comment block at the top of `install.sh` for the full list.
- `./sichos-setup.sh` — an interactive full-screen TUI (hand-rolled with raw ANSI escapes, not gum —
  gum's widgets can't coexist with a persistent sidebar) that lets you pick options across a series of
  steps (Hostname, Time & Region, Repositories, Option Packages, Gaming, Browser, Git, SSH, Debug,
  Finalize) and then `exec`s `install.sh` with the right env vars/flags. Nothing touches the system until
  "Install" is pressed on the Finalize step.
- **Hyprland config** (`hypr/*.lua`): once deployed to `~/.config/hypr`, Hyprland reloads automatically
  on save — no restart needed for most changes. Uses the Lua-config build of Hyprland from the
  `lionheartp/Hyprland` COPR (not the standard `hyprland.conf` format), split into per-concern files
  required from `hyprland.lua` (`monitors`, `autostart`, `env`, `permissions`, `look_and_feel`, `layouts`,
  `misc`, `screen_sleep` (idle screen-off; black instead of dpms on monitors that can't stay in standby),
  `input`, `keybindings`, `workspaces`, `window_rules`), plus `programs.lua` (terminal/browser/
  file manager, required by `keybindings.lua`; install.sh's browser choice patches its deployed copy and
  `update.sh`'s `patch_like_deployed` carries that over). `workspaces.lua` implements a dynamic
  workspace pool (SUPER+N binds, monitor hotplug, persisted state under `~/.local/state/sichos/`) —
  read its header comment before touching workspace behavior.
- **quickshell config** (`quickshell/`): once deployed to `~/.config/quickshell`, hot-reloads
  automatically on save.
- To manually verify a deployed change without a full reboot: `hyprctl reload` (Hyprland), or just save
  the `.qml` file (quickshell). Full-session things (SDDM/Plymouth/env vars read at Hyprland startup)
  need a reboot or `sudo systemctl restart sddm` — `install.sh`'s final output block spells out exactly
  which of its changes are already live vs. need one.
- `hyprctl eval 'hl.<call>(...)'` is how one-off Lua calls get injected into the running Hyprland
  instance from a script (see `quickshell/scripts/autostart-launch.py`) — `hyprctl dispatch exec` does
  **not** work on this Lua-config build (no bare global `exec`); only `hl.exec_cmd`/`hl.dsp.exec_cmd` do.
  `eval` runs in the same Lua VM as the config, so globals a config file defines are callable from it —
  that's how quickshell reaches logic that must stay in Lua (e.g. `SichosWorkspaces.moveToMonitor(id,
  "DP-1")` in `workspaces.lua`, used by the bar's workspace right-click menu). Dispatcher argument
  tables are undocumented in `/usr/share/hypr/stubs/hl.meta.lua`; constructing one with bad args
  (`hyprctl eval 'hl.dsp.workspace.move({})'`) returns an error naming the required fields, without
  dispatching anything.

## Architecture

### Hyprland (`hypr/`)

Lua config files, each owning one concern and `require()`'d from `hyprland.lua`. The load-bearing
subtlety across this whole config used to be that **`graphical-session.target` never activated** (it
predated the SDDM switch and wasn't specific to greetd's old autologin — the session launched via the
plain `hyprland.desktop` wayland-session entry, not a `uwsm`-managed one, so nothing bridged compositor
startup to systemd's user session targets). **That's no longer unconditionally true**: SDDM's session
picker remembers the last choice, and once `hyprland-uwsm.desktop` (`Exec=uwsm start -e -D Hyprland
hyprland.desktop`, also in `/usr/share/wayland-sessions/`) gets picked, uwsm properly bridges the
session and `systemctl --user is-active graphical-session.target` reports active — confirmed live.
Whether the plain `hyprland.desktop` entry is still ever selected (fresh installs, a user picking it
manually) is unverified, so treat target activation as session-dependent, not guaranteed either way.
Given that, xdg-desktop-portal(-hyprland/-gtk), hyprpolkitagent, hyprsunset, and hypridle were migrated
off plain-background-process launches onto their packaged `systemd --user` units (portals are
`Type=dbus`, activate on demand; the other three are `systemctl --user enable`d — done by `install.sh`,
right after the Hyprland config step) — see `autostart.lua`'s opening comment for the full rationale,
and `IdleToggle`'s settings save, which now `systemctl --user restart`s hypridle instead of the old manual
`pkill; relaunch` dance (hyprsunset needs no restart: the shell runs its schedule). This only
actually starts anything under the uwsm-managed session — the units gate on
`ConditionEnvironment=WAYLAND_DISPLAY` in systemd's user-manager environment, and uwsm is specifically
what exports that; under the plain `hyprland.desktop` entry these stay inactive and nothing autostarts
them at all (no manual fallback anymore) — so the plain entry is no longer fully supported by this repo
unless someone reintroduces one. What target activation DOES also affect regardless of any of this:
`systemd-xdg-autostart-generator` unconditionally processes every `/etc/xdg/autostart/*.desktop` entry
once the target's active, independent of anything `autostart.lua` does — this is why an unrelated
package install can suddenly autostart something (e.g. `xwaylandvideobridge`, since removed) that never
used to run. See the Keyring section below for a case where this actually mattered (gnome-keyring's own
XDG autostart entries racing the manual keyring unlock) before that unlock got hardened against it. Read
`autostart.lua`'s comments before "fixing" something by pointing it back at systemd.
`install.sh`/`sichos-setup.sh` patch freshly-deployed
copies under `~/.config/hypr` in place for `--vm`/`--alt`/browser selection (via `sed`), never the repo's
own files.

### quickshell (`quickshell/`)

`shell.qml` is the entry point (`ShellRoot`). It uses `Variants` to create one `Bar`, `NowPlaying` and
`IdleDimOverlay` per screen, plus single top-level windows (`Launcher`, the `*OSD`s, `Notifications`).
`Bar.qml` sits beside it at the top level; everything else lives in `quickshell/modules/`:

- **Singletons** (`pragma Singleton`): `Theme.qml` (palette plus the shared surface/type tokens — see
  "UI style" below),
  `ShellState.qml` (cross-window state that both the per-screen `Bar` and the single `Launcher` need to
  see — sunset, idle-inhibit, bar-solo screen, and `activePopup`/`activePopupScreen`, which allow only one
  toggle popup open at a time and only on the screen that opened it; also hosts `IpcHandler`s for
  `quickshell ipc call ...` from keybindings), `BarSettings.qml` (which right-side widgets are enabled
  and in what order, edited from the launcher's Settings > Bar Widgets folder), `AppIndex.qml`.
- **`Bar.qml`, the split hub and the Control Center** → [docs/control-center.md](docs/control-center.md).
  Workspaces + Now playing on the left; the clock at true screen center with a hover-revealed toggle
  row (Stay Awake, Mic, Do Not Disturb) left of it; the right side is data-driven
  (`BarSettings.orderedIds()` / `componentFor(id)`). Every hover popup and the split hub's cards (Now
  playing, Today, Weather, Notifications, Controls = `QuickSettings.qml`, the "Control Center", SUPER+N)
  render a `MorphContent` into the bar's one `MorphPopup` card -- no popup owns a window, one is open at
  a time (`ShellState.activePopup`), and moving between them reshapes the one card. Text entry in a popup
  goes through `ShellState.keySink`. The doc also covers the Control Center's pages, its editable tiles
  (`ControlCenterTiles`), keyboard navigation, the media list, and which JSON each switch persists to.
- **`Launcher.qml`** (SUPER+Q; by far the largest file): search field, category rail, list and detail
  pane, calculator, the paired phone's apps → [docs/launcher.md](docs/launcher.md).
- **Settings app** (`SettingsWindow.qml`, SUPER+I, `quickshell ipc call settings open <page>`): a real
  `FloatingWindow` inside the shell process, one `Settings<Name>Page.qml` per entry of the
  `SettingsState.pages` catalogue (which doubles as the roadmap) → [docs/settings-app.md](docs/settings-app.md).
  Read it before adding or changing a page: the `Settings*` component rules, the offscreen renderer, and
  the JSON-the-Lua-reads pattern for Hyprland-side settings.
- **Display modes** (SUPER+P; `DisplayModeMenu.qml`, `DisplayMode` singleton, also a segmented control in
  Settings > Displays, the Display popup and the Control Center's "Displays" tile): Built-in only / Mirror / Extend / External only. The logic is
  `hypr/keybindings.lua`'s `applyDisplays` (global `SichosDisplayMode.set(mode)`, called via `hyprctl eval`;
  state in `~/.local/state/sichos/hypr-displaymode.lua`, mirrored to `display-mode.json` for the shell), which
  also owns the lid: connected outputs come from `/sys/class/drm`, the panel is only disabled once another
  output is up, and unplugging the last external goes back to Extend. Any new thing that turns outputs on or
  off belongs in `applyDisplays`, or the next config reload / hotplug undoes it.
- **`ClipboardPicker.qml`** (SUPER+SHIFT+V), **`EmojiPicker.qml`** (SUPER+PERIOD) and
  **`WallpaperPicker.qml`** (SUPER+SHIFT+W; `scripts/wallpaper.py`, which also re-tints the palette to the
  wallpaper and renders the bar scrim) → [docs/launcher.md](docs/launcher.md).
- **`PowerMenu.qml`**: Lock/Suspend/Log Out/Reboot/Shut Down, opened by the laptop power key
  (`XF86PowerOff` bind → `quickshell ipc call power toggle`, falling back to `hyprshutdown`). The key
  only reaches Hyprland because `autostart.lua` holds a logind `handle-power-key` inhibitor
  (`systemd-inhibit … sleep infinity`) — otherwise logind's default `HandlePowerKey=poweroff` shuts
  the machine down by itself. No root/logind.conf drop-in involved.
  Log Out/Reboot/Shut Down (also the launcher's Power folder, via `quickshell ipc call power run
  <id>`) don't use hyprshutdown's UI: the card sends every window a close request, lists the ones
  still open with app icons, and runs `systemctl reboot`/`poweroff` (or `hl.dsp.exit()`) once they're
  gone or after a 3-second countdown, Esc cancelling. hyprshutdown (themed by `hypr/hyprtoolkit.conf`)
  is only the keybinding's fallback and `system-update-run.sh`'s reboot.
- **Music Search** (`Shazam.qml`, SUPER+SHIFT+M, SongRec) and **LocalSend** (`LocalSend.qml`,
  `scripts/localsend.py`: the protocol spoken directly, drag-to-bar shelf, receiving, trusted devices)
  → [docs/localsend-music-search.md](docs/localsend-music-search.md).
- **Screen Recording** (SUPER+R at once, SUPER+SHIFT+R brings the recording bar up idle with its settings first, Control Center tile `record`, launcher Controls, the bar's red
  `RecordingIndicator.qml`; `scripts/screen-record.py` + gpu-screen-recorder): the recorder runs in a detached
  supervisor, not under quickshell, so a hot-reload can't kill it mid-file; `ScreenRecord.qml` just watches
  its state file. A monitor is recorded as its workspace through the portal (our picker,
  `hypr/xdph.conf`), whose fresh render skips the `no_screen_share` red frame and controls pill on that same
  screen; regions stay on KMS with both just outside. One bar (`RecordingControls.qml`) is both the idle
  settings card and the status: size/bitrate, codec · encoder · fps · quality (opens `RecordingSettingsRows.qml`;
  pointer/audio/quality/bitrate change live), Desktop/Mic mute of gsr's own streams, a webcam overlay (`RecordingCamera.qml`,
  in the video); the Print keys hide it via `screen-record.py without-ui`, or screencopy shows it black → [docs/control-center.md](docs/control-center.md#screen-recording).
- **Folder Sync** (Syncthing; Control Center tile `foldersync` + page `qs-sync`, Settings > Folder Sync,
  launcher Controls; `FolderSync.qml`, `scripts/folder-sync.py`): a front end for Syncthing's packaged
  user unit and REST API -- Syncthing keeps all of its own state, nothing is mirrored into quickshell JSON.
  An always-on device (e.g. a phone) is meant as the hub; `install.sh` opens firewalld's `syncthing`
  service → [docs/control-center.md](docs/control-center.md#pages).
- **Dictation** (hold SUPER+H, or tap/tap; Settings > Apps > Dictation, launcher Controls; `Dictation.qml`,
  `DictationOSD.qml`, `scripts/dictation.py`): local Whisper (faster-whisper on the CPU, in a venv made on
  first use) in a detached daemon that types the text with wtype. The key's release is detected by key
  repeat stopping, since no release bind fires when SUPER comes up first → [docs/dictation.md](docs/dictation.md).
- **Phone mirror** (SUPER+X; `PhoneMirrorState.qml`, `PhoneMirrorPanel.qml`, `scripts/phone-mirror.sh`: a
  real scrcpy window docked to a monitor edge with quickshell surfaces lined up with it) and **Phone**
  (`Sichlink.qml`, Control Center page `qs-phone`: front end for the separate sichlink daemon,
  `~/Work/sichos/sichlink`) → [docs/phone.md](docs/phone.md).
- Python helper scripts (`quickshell/scripts/*.py`) are invoked as subprocesses by QML for anything
  better done outside JS — `list-apps.py` (enumerates installed `.desktop` entries as JSON),
  `autostart-launch.py` (launches user-selected autostart apps with each app's real "start minimized"
  CLI flag — see its own header comment for why this repo refuses compositor-side window-hiding hacks),
  `weather.py` (IP-geolocated Open-Meteo current/8-hour/7-day forecast incl. per-hour `isDay` for
  night icons; caches to `~/.config/quickshell/weather-cache.json`, which the `Weather` singleton reads on startup
  — `WeatherSection.qml`'s "This week" range bars all share one week-wide min..max scale so days compare at a
  glance, iOS-style, with a dot for the current temperature on today's bar), `claude-usage.py`, `agy-usage.py`, `save-monitor-config.py` (writes the Display
  widget's changes, including VRR, back into the deployed `~/.config/hypr/monitors.lua`),
  `clipboard-list.py` (cliphist history as JSON, image entries decoded once into a thumbnail cache
  under `$XDG_RUNTIME_DIR/sichos-clipboard/`), `lyrics.py` (LRCLIB lyrics for the Now playing card, synced
  LRC parsed to `{t, text}` lines, cached in `~/.cache/sichos/lyrics/` -- see docs/control-center.md's "Media list").
- **Custom widgets** (`CustomWidget { name: "..." }`, `modules/CustomWidget.qml`) load
  `~/.config/quickshell/custom/<name>/main.qml` — user-local, kept outside this repo
  (e.g. `alert-widget`, whose source is `~/Work/sichos/alert-widget`). To use shared modules from such a file, `import
  qs.modules`: it resolves to the *same* singleton instances the shell uses (verified in a throwaway
  instance with the same symlinked layout — one `Theme` creation, same identity). A relative `import
  "../../modules"` does **not** work: `pragma Singleton` isn't honored for a URL-loaded file outside the
  config's import scan, so `Theme.*` reads `undefined`. The Loader resolves its source only once — editing
  a custom widget needs a full quickshell restart (`quickshell kill; hyprctl eval
  'hl.exec_cmd("quickshell")'`), not a hot-reload.
- Config/state written by the launcher (e.g. `~/.config/quickshell/autostart-apps.json`) lives under the
  deployed `~/.config/quickshell` tree, not in this repo.
- **Notifications** are split three ways: `Notifications.qml` is the `NotificationServer` and the live
  toasts (including grouping consecutive same-app+summary notifications into one toast while it's on
  screen) — drawn on **every screen** (a toast window per screen via `Variants`), with hidden/hover state
  shared by notification id so closing or hovering a toast on one screen applies to all; `NotificationHistory.qml` (singleton) is the persisted history in
  `~/.config/quickshell/notification-history.json`, with its own folding of consecutive repeats, plus
  a non-persisted registry of live `Notification` objects so a history entry can still invoke its
  sender's actions; the split hub's Notifications card (`NotificationsCard.qml` + `NotificationEntry.qml`, from the bell) shows it -- the
  old drawer is gone. Clicking a toast or card entry
  runs the notification's `default` action, else `NotificationHistory.focusOrLaunchApp()`. Phone notifications (sichlink) get a
  `PhoneBadge.qml` on their icon, recognised by their app icon path under `~/.cache/sichlink/notification-icons/`. A card entry of one has a bell button that mutes/unmutes its app (`Sichlink.muteApp` → the phone's own list, also
  edited in the sichlink app's "Choose apps" and the Phone page).

#### UI style

Every popup, OSD, the launcher and notifications share one card style driven entirely by `Theme.qml`
tokens (`surface*`, `control*`, `hoverFill`/`selectedFill`, `track*`, `card*`, `surfacePadding`,
`sectionSpacing`, `open*`) — new UI should use those tokens, not color/radius/size literals. Surface
cards are `Squircle.qml` (continuous corners via QtQuick.Shapes; `radius: Theme.surfaceSquircleRadius`,
`Theme.cornerSmoothing`, and `borderColor`/`borderWidth` instead of `border.*`), not `Rectangle` —
controls inside them stay plain `controlRadius` Rectangles. Conventions
the existing popups follow: header = `HeaderIcon { glyph: ... }` + bold title at `fontSize` in a `Row`;
body text, buttons and checkboxes at `fontSize - 1`; section headings are `SectionLabel.qml` (small bold
caps in `textDim`, the same as the launcher's rail/list group headings -- use it, not a styled `Text`);
captions `fontSize - 3`. **Control Center pages** (every `qs-*` page, and the same
popups when the bar opens them) share the main page's tile look through `PageHeader.qml` (Back + title,
the page's main switch/pin/text action on the right; no header icon, no separator), `PageRow.qml` (a
filled row with a round icon badge -- accent while `active`, `selected` fill, bold title + status,
trailing controls as children, optional chevron strip; `compact` for lists), `Segmented.qml` (sliding
accent pill), `SliderRow.qml` (icon + slider + value, the main page's volume row) and `StepButton.qml`
(round −/+); settings apply as they change (no Save buttons). Use those for a new page instead of flat
text rows, checkboxes or bordered button rows. Text uses `Theme.uiFontFamily` (Inter); anything that renders Nerd Font glyphs
must keep `Theme.fontFamily` (Inter has none of them). The bar itself stays on the Nerd Font.

**Nerd Font glyph sizing/centering.** Nerd Font Mono icons don't share an ink-to-em ratio and sit on
the text baseline, so a plain `Text` at a given `pixelSize` reads smaller than adjacent text and visibly
low, and different glyphs at one `pixelSize` look different sizes. The bar solves this with
`BarIcon.qml` + `Theme.barIconInkHeight`; popup headers with `HeaderIcon.qml`, which fits each glyph's
*ink* into a `Theme.headerIconSize` box (an ink height, not a font size; width capped at 1.1×) and
centers it — for bold Inter the title's line-box middle and cap-height middle coincide within 0.25px, so
plain Row centering then lines icon and title up. Don't trust `TextMetrics.tightBoundingRect` for these
glyphs: its top is correct but its **bottom is clamped to the baseline**, so glyphs whose ink ends above
it (cloud, gamepad) get measured too tall and render small and high; its width is also just the advance
(every glyph reports 60 at 100px). `HeaderIcon` therefore carries a `_measured` table of real ink bounds
(at pixelSize 100, relative to pen origin/baseline) for every header glyph in use, falling back to
`tightBoundingRect` for unknown ones — **a new header glyph must be measured and added to that table**
(see "Measuring/inspecting UI offline" below).

Bar popups are hover-driven (`ShellState.activePopup`, one open at a time). A click-driven one (e.g.
`WorkspaceMenu.qml`) uses `HyprlandFocusGrab`, activated a tick *after* the window shows — bound
straight to `visible`, the grab can silently fail to take and the menu never closes — plus a
hover-leave close as a fallback. Open animation is `SurfaceAppear { target: <card>; shown:
<window>.visible }` inside the card; closing is deliberately instant.
Reduce motion (`Theme.reduceMotion`, = Hyprland's animations switch in `look.json`): any animation that
moves, resizes, scales or rotates takes `duration: Theme.dur(ms)` (0 while it's on); fades, colour changes,
spinners and carets keep their timing, and a decorative loop adds `&& !Theme.reduceMotion` to its `running`.
Status colours (`critical`, `urgent`) are fixed hues that `wallpaper.py` doesn't re-tint (`FIXED`).

### cage patch (multi-monitor SDDM login)

Stock `cage` (SDDM's Wayland greeter compositor, see above) always maximizes every client
toplevel to the *union* of every connected monitor's geometry — confirmed in its source
(`view.c`'s `view_position()`: `wlr_output_layout_get_box(layout, NULL, box)`, unconditionally,
no per-output placement exists anywhere in cage). This breaks any client that fullscreens one
toplevel per screen on its own output, which is exactly what SDDM's greeter does
(`GreeterApp::addViewForScreen`: `setScreen()` then `showFullScreen()` — confirmed via SDDM's own
source this *does* send `xdg_toplevel::set_fullscreen(output)` with that specific output). Result
on a real multi-monitor machine: the login screen gets stretched across the combined resolution of
every monitor instead of each screen showing its own correctly-cropped background — confirmed live
across a 3-monitor L-shaped layout (two side by side, laptop panel below-left,
`hypr/monitors.lua`), including a debug build that showed each of SDDM's own per-screen QML views
only ever knows about *its own* screen (`screenModel` is deliberately scoped per-view — see SDDM's
own `GreeterApp.cpp` comment — so no amount of QML/theme changes can work around this; it has to be
fixed in the compositor).

`cage/cage-fullscreen-per-output.patch` fixes this at the source — the smallest possible change
(three files: `view.h`/`view.c`/`xdg_shell.c`) that makes `set_fullscreen()` actually read and
remember the client-requested output (by name, not a cached pointer, to stay safe across output
hotplug) and use *that* output's box instead of the union. `install.sh`'s `==> SDDM` step builds
this fresh each time from whatever cage version Fedora currently ships (`dnf download --source
cage`), rather than a version pinned in this repo, so it keeps working across Fedora version
bumps without needing to be updated here — if the patch ever stops applying because upstream's
`view.c`/`xdg_shell.c` changed structurally, the build fails loudly (visible `rpmbuild` error)
rather than silently keeping an old, unpatched cage. No upstream fix exists as of this writing;
the same commit also lives on a fork for reference: https://github.com/themngn/cage, branch
`fullscreen-per-output`.

### Keyring / Electron apps

A recurring theme across `install.sh`, `autostart.lua`, and `packages.txt`: Electron apps' `safeStorage`
(Element, Vesktop) needs `org.freedesktop.secrets` reachable or they show a blocking dialog on every
launch. `autostart.lua` manually unlocks `gnome-keyring-daemon` with a blank passphrase every boot —
originally a holdover from greetd's old autologin (no password prompt, so PAM's own
`pam_gnome_keyring.so` auto-unlock never ran), it was briefly removed on the theory that SDDM's real
password login would make it redundant (`/etc/pam.d/sddm` does list `pam_gnome_keyring.so` in both its
`auth` and `session` stages). **That theory tested false against a real reboot+login**: `journalctl -b 0`
showed zero `pam_gnome_keyring` activity, and the first thing to touch `org.freedesktop.secrets`
afterward D-Bus-activated a bare daemon with nothing already running — instead of a real "login" keyring,
gnome-keyring fell back to interactively prompting for a brand-new "Default keyring" *and* rewrote the
`default` alias file to point at that instead of "login", so it kept prompting on every subsequent access
too (apps resolve the "default" alias, not the literal name "login"). PAM integration with gnome-keyring
just doesn't work under this SDDM setup — full stop, not an autologin artifact. So the manual unlock is
back for good, blank passphrase and all (the stray "Default keyring" got backed up as
`Default_keyring.keyring.bak-<timestamp>` under `~/.local/share/keyrings/`, alias reset back to "login").
The other two pieces are unrelated to any of this and always needed regardless: a `flatpak override
--talk-name=org.freedesktop.secrets` for Element/Vesktop in `install.sh`, and a desktop-entry override
(`desktop-overrides/*.desktop`) adding `--password-store=gnome-libsecret` (Chromium doesn't recognize
`XDG_CURRENT_DESKTOP=Hyprland` and won't auto-pick that backend otherwise) — touching only one of the
three reintroduces the dialog.

## Change checklists

Things that silently break if one half of a change is missing:

- **New deployed location** → a `dest_for` / `sys_dest_for` case in `update.sh` (plus the matching
  `install.sh` system step); a deploy-time patch or a setting the UI writes into a deployed file → a
  `patch_like_deployed` case; an every-machine package → `packages.txt` / `sichos-packages.txt`, never a new
  `install.sh` step. A change to `update.sh`'s behaviour → `UPDATING.md`.
- **New `Theme.qml` tokens** → when hand-deploying, copy `Theme.qml` first. Token names must not start with
  `on` (QML reads `onX` as a signal handler).
- **Palette change in `Theme.qml`** → the same change in `wallpaper.py`'s `BASE`, then run
  `wallpaper.py colors on`, or `theme-colors.json` keeps serving the old values.
- **New glyph** in a header, badge or the Settings sidebar → measured into `HeaderIcon`'s `_measured` table.
- **New bar toggle** → `anyToggleHovered`, and `toggleRowPopupOpen` if it has a popup.
- **New Control Center tile** → an id in `ControlCenterTiles.allIds`, cases in QuickSettings'
  `tileInfo()`/`tileToggle()`, per-size content in `tileView()`; then deploy and regenerate the tile sheet
  (`~/Documents/sichos/tiles-gen/gen.sh`). Do that after every Control Center change.
- **New persisted setting** → its own JSON under `~/.config/quickshell` (see "What persists where" in
  `docs/control-center.md`). Hyprland-side settings go in JSON the Lua reads, applied live with `hyprctl
  eval` -- never edits to deployed `.lua` files.
- **New keybinding** in `keybindings.lua` → the Settings app's Shortcuts page (a hand-written cheat sheet).
- **New or renamed feature** → one name on every surface (Control Center tile, launcher Controls, Settings).
- **Anything that turns outputs on or off** → inside `applyDisplays` (`hypr/keybindings.lua`).
- **New or changed Settings page** → the component rules in `docs/settings-app.md`, then look at it with
  `~/Documents/sichos/settings-gen/render.sh`.

## Conventions

- Every non-obvious decision is explained with an inline comment at the point of change, often citing
  what was tried/observed (error text, `strings`/`busctl` output, a specific race) — match this level of
  detail when adding similarly non-obvious logic; don't add comments that just restate what the code does.
- `install_file()` (in `install.sh`) is the standard pattern for deploying any plain config file: back up
  a differing existing destination as `.bak`, then copy. Reuse it rather than hand-rolling `cp`/`cmp`.
  New config to deploy should be threaded through both `install.sh` (add an `install_file` call or extend
  an existing loop) — new interactive options additionally need `sichos-setup.sh` wiring (an `ITEM_TARGET`/
  `DEBUG_TARGET`/etc. entry and its render/activate/env-arg handling).
- New optional apps go in `sichos-setup.sh`'s `ITEM_TARGET`/`ITEM_DESC`/`ITEM_GROUP` maps (Option
  Packages) or `GAMING_*` (Gaming step) — verify the Flatpak app ID actually exists (e.g. `flatpak search`)
  before adding it rather than trusting memory. Prefer Flatpak (`FLATPAK:<app-id>`) over a new DNF
  package unless there's a concrete reason to want native (see Steam's own comment in `install.sh` for
  what that reason looks like).
- Only add an app to autostart-with-minimize (`autostart-launch.py`'s `MINIMIZE_FLAGS`) if it has a real,
  verified CLI flag for starting minimized/hidden — never a compositor-side "hide the window" workaround.
- Root steps in `install.sh` run as the normal user with `sudo` per command, never the whole script under
  `sudo`: anything filled in from `$(id -un)`/`$USER` (e.g. sshd's `AllowUsers`) would silently become
  `root`. The sshd drop-in is `00-sichos.conf` because sshd keeps the *first* value per keyword across
  included files (Fedora's `01-`/`50-` files beat a `99-`); `sshd -T`, not `sshd -t`, shows what won.
