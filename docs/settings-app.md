# Settings app

Split out of `CLAUDE.md` -- read that first (deploy/test workflow, UI style, the change checklists). Same rules as there: keep this in step with the code.

- **Settings app** (`SettingsWindow.qml`, SUPER+I, `quickshell ipc call settings open <page>`,
  `applications/sichos-settings.desktop`): a `FloatingWindow` -- a real xdg-toplevel (class `org.quickshell`,
  title "Settings"; it tiles, no window rule; background = kitty's, `Theme.background` at
  `BarSettings.terminalOpacity`, unblurred, so it matches the bar and terminal -- solid under HDR or the Opaque
  switch; it needs `surfaceFormat.opaque: false` or the alpha draws over black), so it tiles, focuses and
  takes keyboard focus like any app (plain `TextInput`s work, no keySink). It runs inside the shell process on
  purpose: pages drive the same singletons as the Control Center, and a second quickshell instance would
  duplicate them (ShellState's Night Light schedule, IPC targets). `SettingsState` holds open/page (in
  `PersistentProperties`, so a reload reopens it on the same page) and the page catalogue (`pages`: KDE System
  Settings' layout -- category headings (`group`: Network, Devices, Appearance, Apps & Windows, System; a group
  with nothing built yet is hidden, `visibleGroups`, its pages still found by search), glyph, search keywords,
  `pending` = listed as "Soon", not built yet; the catalogue already holds the whole planned tree, so it doubles
  as the roadmap; an entry with `children` is a collapsible sidebar item (an accordion: one open at a time)
  whose subpages are what opens -- opening the parent opens its first built child, and a child is a `section` of the parent's page component, each page hiding the
  parts `shows(section)` rules out, so switching siblings doesn't rebuild it); each page is
  `Settings<Name>Page.qml`, picked in `SettingsWindow.pageComponent()`, built from `SettingsRow` (a `PageRow`
  with `solid` fill; a row holding a `Switch` toggles it from anywhere on the row), `SettingsCard` (the same
  badge-at-x=10 / text-at-x=52 / right-inset-10 geometry with content under the title (a `compact` row's smaller badge is centred in the same 32px column, and `SettingsField` and the slider track use the same edges, so everything on a page lines up) -- `SettingsSlider` is one, as is any
  full-width segmented control or chip row: never a bare control or a "label + chips" Row on the page
  background), `SettingsSegmented` (sizes itself to its labels inside a row, `width: parent.width` in a card),
  `SettingsOptionRow` (radio rows, for choices that each need a line of text), `SettingsField` (every text
  field: glyph, placeholder, trailing buttons), `SettingsCaption` (the one note style under a group),
  SectionLabel (not one that only repeats the page's title; a second one inside the same Column gets `topPadding: 12`, or sections run together), and
  `SettingsButton`; no control sits beside a SectionLabel -- it goes in a row -- and a row that expands a list
  underneath shows a chevron_down, not the navigation chevron. Controls
  sit on `Theme.settingsFill` (near-opaque, `settingsTint()` for hover/selected) over the see-through window.
  Every badge/sidebar glyph must be in HeaderIcon's `_measured` table. `~/Documents/sichos/settings-gen/render.sh
  [pages] [config dir]` renders every page offscreen (sandbox HOME, real data, ~5 min for all; pass the repo's
  `quickshell/` to see undeployed edits) -- look at the pages after a change instead of guessing. The
  sidebar is keyboard-driven like the launcher's rail (`navKeys`: ↑/↓ move and open, →/Enter open a parent, ←
  close it, Ctrl+1..9 a group, `/` or typing searches). A feature has one name on every surface (Do Not Disturb,
  Power Mode, Solid Background, DNS, Custom Widgets, About this System) -- keep the CC tile, launcher
  Controls and Settings labels in step. Every catalogue entry is built (`pending` is for new ones). Pages
  (`SettingsXPage.qml`, plus shared `SettingsSlider`/`SettingsStepRow`/`SettingsChoiceRow` -- the last an inline dropdown): Network (NetInfo, the Wi-Fi list with the
  password asked inline, DNS = DnsSettings: the servers resolved really uses + Test, Automatic or a provider + blocking level, custom resolver, DNS over HTTPS, DNSSEC, Hotspot), Proton VPN (VpnStatus), Folder Sync
  (`SettingsFolderSyncPage.qml` over `FolderSync`, see control-center.md: on/off, requests -- an offered folder
  gets a path field --, Add a folder (path typed or picked with `zenity --file-selection --directory`, an
  optional name, which devices get it), each folder's state/Open/Pause/Rescan/Remove and per-device sharing
  chips, devices with Hub (introducer) / Accept its folders (autoAcceptFolders) / Pause, Add a device by ID
  (+ optional name and address: a bare host means `tcp://host:22000`), this device's name, ID, Copy and QR
  code (`qrencode`, what Syncthing's Android apps scan), Allow Syncthing in the firewall (`pkexec`, Fedora's
  stock `syncthing` firewalld service) and the web UI; Remove takes a second click), Sound (AudioInfo; Applications also has the Now playing lyrics switches, LyricsSettings), Displays (Display
  Configuration = `SettingsDisplayConfig.qml` over **`DisplayConfig`** -- mode/scale/rotation/position/VRR apply+save,
  moved out of DisplaySettings' popup, which forwards to it -- laid out like other desktops: the arrangement map
  (**`MonitorArrangement.qml`**, shared with the popup: click picks, drag moves) over the picked monitor's dropdowns,
  with a 10 s keep-or-revert; Night Light via ShellState incl.
  `setSunsetTimes`; HDR; Text Rendering = `OledText`: QD-OLED subpixel strength for the shell and Firefox, read by `oled-text/`'s `launch` at start, see deployment.md), Bluetooth (`BluetoothDevices`, the logic moved out of BluetoothIndicator), Keyboard, Mouse
  & Touchpad, Pen Tablet (TabletSettings), Phone (Sichlink/PhoneMirrorState in four sections), Wallpaper & Colors
  (wallpaper.py), Transparency & Effects, Bar (BarSettings, pins, CustomWidgets), Accessibility, Apps (Default Apps
  = `scripts/default-apps.py`; Startup Apps = AutostartApps + `scripts/xdg-autostart.py`, which turns
  /etc/xdg/autostart entries off with a Hidden=true user copy; Hidden Apps; Search & Launcher, Clipboard & Emoji,
  Screenshots, Screen Recording = `ScreenRecord`'s settings, see control-center.md, Dictation =
  `SettingsDictation.qml`, see dictation.md), Windows & Workspaces, Shortcuts (a hand-written cheat sheet -- a new bind in keybindings.lua belongs
  there too), Notifications & Focus (DND, toast length = `ShellState.toastSeconds`, Game Focus), Power (incl. the idle
  timers = **`IdleSettings`**, moved out of IdlePopup, which now only shows it; it also writes the fixed 30s screen-off on the lock screen), Privacy & Security
  (`scripts/system-status.py`: firewalld/sshd/fail2ban state -- firewalld's queries are polkit-gated and prompt
  from the session, so its rules are read only on request -- portal permissions, History & Recents with clear
  actions), Date, Time & Language (TimeRegion; names/samples/picker rows are **`LocaleNames`**, moved out of
  Launcher.qml, which forwards to it), Updates (incl. fwupd firmware), Snapshots (`system-status.py snapshots` + plain `snapper` calls on
  the root config: the timeline and its keep counts, take/keep/delete/browse; snapperd answers only users its
  `ALLOW_GROUPS` names -- install.sh sets `wheel` + `SYNC_ACL`, the page offers the same once via pkexec -- and
  `set-config` stays root-only even then, so settings go through pkexec, −/+ clicks batched into one prompt;
  restoring is Btrfs Assistant's, no `snapper rollback` on Fedora's layout), Storage & Drives (df/lsblk,
  udisksctl), About.
  Polling singletons get a `settingsShown`/`active` the page binds (Hotspot, VpnStatus, FolderSync, Sichlink, AudioInfo,
  NetInfo, PowerInfo), and the Loader only builds a page while the window is open. Hyprland-side settings it adds
  go in JSON the Lua reads, never edits to deployed `.lua` files, each applied live with `hyprctl eval`, the
  JSON's missing keys = the old hardcoded values: `pointer.json` (MouseSettings -> input.lua; the swipe is an
  `hl.gesture()` with no remove call, so toggling it reloads), `keyboard.json` (KeyboardSettings -> input.lua:
  layouts, Caps/Compose kb_options, repeat, numlock; a change reloads the keymap, back to the first layout),
  `look.json` (LookSettings -> look_and_feel.lua: layout, gaps, rounding, dim inactive, resize on border,
  animations, cursor hiding; cursor size -> env.lua at startup, live via `hyprctl setcursor` + gsettings),
  `programs.json` (default-apps.py -> programs.lua's terminal/browser/fileManager over its own values, which stay
  the fallback install.sh patches; binds take them at load, so the page reloads Hyprland). Text size in apps is
  GNOME's text-scaling-factor; zoom is a live-only `cursor:zoom_factor`.
