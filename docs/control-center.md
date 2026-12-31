# Bar, split hub and Control Center

Split out of `CLAUDE.md` -- read that first (deploy/test workflow, UI style, the change checklists). Same
rules as there: keep this in step with the code.

## Bar layout (`Bar.qml`)

- **Left**: a monitors icon (`WorkspaceMapButton.qml`), the workspaces/submap, then Now playing
  (`NowPlayingButton.qml`, see the hub below). Every bar lists the whole pool (ids are global), but
  workspaces shown or parked on *other* monitors are dimmed (to 25%, full opacity on hover), and the one showing on
  this bar's monitor is underlined (accent while that monitor has focus; a faint line under what the other
  monitors show). Empty ones (free pool ids, or one shown empty elsewhere) get the same dim look. Hovering the icon opens `WorkspaceMapPopup.qml`
  (popupId `workspaces`): the monitors drawn to scale with what each shows and what's parked on it, then the
  free pool. Clicking switches to that workspace. The bar shows an icon, not a miniature of the arrangement
  (an unusual layout would read as noise in the bar).
- **Center**: the clock, at true screen center. To its left is a toggle row (`*Toggle.qml`, all built on
  `Pill.qml`: Idle (Stay Awake), MicMute, NotificationMute (Do Not Disturb); Night Light/HDR/Game
  Focus/Transparency/Bar Solo were dropped from it -- they're Control Center switches only; their
  `*Toggle.qml` files are currently unused). The row collapses to zero width and is revealed on hover. A
  new toggle must be added to `anyToggleHovered`, and to `toggleRowPopupOpen` if it has a popup, or the
  row will collapse out from under it.
- **Right**: data-driven -- `BarSettings.orderedIds()` picks which widgets render and in what order via a
  `Loader`/`Component` switch (`componentFor(id)`), so reordering/hiding a widget is a settings change,
  not a `Bar.qml` edit. The toggle row is fixed and outside that system. `QuickSettings.qml` (the
  "Control Center") used to be one of those widgets; it's now fixed at the bar's right end as the
  Controls card's bar item, standing in for Network/Bluetooth/Volume/Backlight/PowerProfile/Battery/
  Display/Phone (disabled by default, still available individually). Its bar icons are those widgets
  instantiated with `Pill.interactive: false` (`enabled: false` isn't enough: Qt 6 still delivers hover
  to disabled items, so a nested pill swallows the outer one's hover).
- **Memory usage** (`MemoryUsage.qml`, BarSettings id `memory`, right after AI Model Usage): percent in use,
  shown only if it was over 90% at some point in the last 15 seconds, red while it still is; a click opens
  btop. `MemoryPressure.qml` reads `/proc/meminfo` every 2s, once for all bars, while the widget is enabled.
- **Privacy indicator** (`PrivacyIndicator.qml`, BarSettings id `privacy`, first in the default order): a
  coloured pill with a mic / camera / monitor icon per kind in use *right now* (green while a camera is
  on, accent while the screen is shared, orange for the mic alone), zero width otherwise. Hover opens
  popupId `privacy`: each app by kind with its icon; the mic device row mutes the default source (the
  same PipeWire mute as MicMuteToggle and the mic key; its chevron opens the mic toggle's own popup),
  each recording app has its own mute, and Stop sharing restarts xdg-desktop-portal-hyprland (no per-app
  stop exists: only the app that opened a portal session may close it). Detection is
  `PrivacyState.qml`, all event-driven: capture streams whose link comes from a real source (not a
  sink monitor, another stream, EasyEffects' own or a loopback), cameras as PipeWire v4l2/libcamera
  nodes with an Active reader plus `scripts/camera-users.py` (inotify on `/dev/video*`, then a `/proc`
  fd scan; v4l2loopback devices such as OBS Virtual Camera are ignored), and screen shares as xdph's own
  Video/Source node (named `xdg-desktop-portal-hyprland`), the app being whoever reads it (a
  `Stream/Input/Video` node, which Quickshell types as Untracked, so it's found through the link). Remembered permissions are a different
  thing: Settings > Privacy & Security.

## Bar hover popups don't own windows

The toggle row's popups, the hub, the right-side widgets with hover popups (AI usage, Bluetooth, System
Update, Display) and custom widgets that opt in (alert-widget) all render a `MorphContent` into the bar's
one `MorphPopup` card. Each widget assigns its content to a property (not a child -- `Pill`'s default
property would lay it out inside the pill), sets `parent: root.popupHost` (passed down from `Bar.qml`;
`CustomWidget` forwards `popupHost`/`screenName` to the loaded widget) and drives `shown`. While one is
open, hovering another slides/reshapes that card into the next popup instead of swapping windows.
Content inside it must not use `<popup>.visible`/`.screen` (it's an Item now -- use `shown`), and
coordinates map into the shared surface (`mapToItem(null, …)`). Click menus (tray, language, workspace)
still use their own windows. A new toggle-row popup also needs its popupId in `toggleRowPopupOpen`.

Text entry in a bar popup (Wi-Fi password, Bluetooth PIN) can't use a TextInput -- a popup surface never
gets keyboard focus -- so the field sets `ShellState.keySink`/`keySinkScreen` and that screen's bar takes
exclusive keyboard focus and forwards keys to `keySink.handleKey(event)`. That focus change makes
Hyprland clear the Control Center's `HyprlandFocusGrab`, which used to close the card the moment a field
opened -- so its grab is suspended (`typing`) while a keySink on its screen is set.

## The split hub

Separate cards, each in the bar's one MorphPopup and hanging from its own bar item, one open at a time,
so moving between them slides and reshapes the one card:

- **Now playing** -- `NowPlayingButton.qml`, an icon per source, paused ones dimmed (play/pause badges
  behind `badges`, off; after a Spotify track change `NowPlaying.qml`'s typed line slides out of
  Spotify's icon there, where it used to replace the workspaces), right of the workspaces;
  QuickSettings' own `hub-media` card, `mediaHost`/`mediaAnchor`, the media list reparented into it
  (see "Media list" below).
- **Today** -- `TodayCard.qml`, the clock. Month grid with ISO week numbers and Google Calendar dots
  (`MonthCalendar.qml`) and beside it, as tall as the grid, the selected day's agenda
  (`AgendaSection.qml` -- one section per day, time on the left, as many rows as fit, topped up from the
  following days up to a month from today, scrolls; ⟳ refreshes). Events come from the `GoogleCalendar`
  singleton, not the per-screen cards, so reminders fire once: `scripts/gcal.py`, read-only Calendar API
  with the user's own Desktop OAuth client, client + refresh token in the keyring (`secret-tool … sichos gcal-client`/`gcal-token`),
  sign-in = `gcal.py auth` in kitty from the agenda's "Connect" row, cache
  `~/.cache/sichos/gcal.json`; reminders are Google's popup reminders via notify-send, fired keys in
  `~/.local/state/sichos/gcal-notified.json` so a hot-reload doesn't repeat them.
- **Weather** -- `WeatherCard.qml`, from `WeatherButton.qml` right after the clock, data from the
  `Weather` singleton; `WeatherSection.qml`, always unfolded.
- **Notifications** -- `NotificationsCard.qml`, the bell `NotificationBell.qml` between the toggle row and
  the clock. NotificationHistory as one stack per app, however interleaved, sorted by newest into
  Messages/Today/Yesterday/Earlier (`AppStack.qml`, `NotificationEntry.qml` cards).
- **Controls** -- `ControlsCard.qml`, the Control Center's own network/battery icons at the bar's right
  end; SUPER+N. Its height is the main page's (a taller page grows it while open), and under every page
  sit the phone card (`PhoneCard.qml`, sichlink: wallpaper preview, lock/battery,
  Mirror/Files/Unlock-or-Display; it opens the Phone page) and then the system strip (`SystemStrip.qml`,
  `SystemStats` CPU/RAM/GPU/network with `MiniGraph.qml` sparklines -> btop, and System Update's state
  via `QuickSettings.updater` -> `qs-update`; three cells a row at this width). Bar.qml passes
  QuickSettings `controlsCard.slot` as its popupHost, so its main page and every page above render in
  that card and cross-fade there; the card keeps the main page's height across the pages that fit in it
  (the Display page's monitor map is capped at 220px: stacked monitors made it the tallest page by far).

Ids: `ShellState.hubCardIds` (custom widgets join it with `ShellState.addCustomHubCard(id)`, e.g.
alert-widget) plus QuickSettings' `pageIds`; QuickSettings' `groupIds` makes them one popup group with
one lock and one focus grab (a hand-off between two grabs is where "closes on a click inside" comes
from). Click toggles a card (`ShellState.toggleHubCard`); while one is open, hovering another card's item
moves the card there (`hoverHubCard`), never opening one from closed. The cards close on a click outside
(HyprlandFocusGrab); while one is open, `ShellState.popupLockGroup` reverts any other popup's attempt to
take over on hover.

## Control Center main page

SUPER+N toggles it on the focused monitor (`quickshell ipc call controlcenter toggle`). Laid out like the
hub mockup: two even columns of 2x1 tiles (round icon badge, name, status, chevron;
`ControlCenterTiles.uniform` forces every tile to 2x1 and hides inline controls on one-row tiles -- saved
per-tile sizes stay in the JSON, unused), volume/brightness sliders whose chevrons open Sound/Display,
the media list, and a footer pinned to the column's bottom edge (the page takes its host's full height):
the version line (hash, branch, `SichosVersion.flags`), with the battery chip (`batteryShort()`) at its
right end, above the power button; then icon-only circle switches for Mic / Night Light / HDR / Opaque /
Game Focus / Stay Awake / Lid (`FooterToggle`: tap = `tileToggle`, right-click/hold = its page; no longer
tiles) and a round power button. The top row has the power profile as three icon segments (Saver /
Balanced / Performance) on the left and the edit pencil (Reset / Done while editing) on the right. The
Phone, System, Updates and Version tiles are gone (version = the footer chip: hash + first
`SichosVersion.flags`, click = `openDetails()`). It also repeats the toggle row's switches (same state
calls, the row itself stays).

**Keyboard**: opened with SUPER+N (`ShellState.controlCenterKeys`), the Control Center is keyboard-driven
through the keySink: a `KeyNav` is the keySink (arrows move spatially, Tab in reading order, ←/→ step a
slider, Enter = click, Shift+Enter = the page, Esc = back/close), and each control on its main page
carries a `KeyFocus` (focus ring, accessible name/role, its actions); a click in the card hands it back to
the pointer. Keyboard focus on the bar can't coexist with the focus grab (any bar focus mode clears it --
tested), so click-outside doesn't close the card in that mode. Sub-pages and the other hub cards
(Notifications, Today, Weather, Now playing) are pointer-only so far.

**Tiles** are Android-style editable (footer pencil: drag to reorder, remove/add -- by badge, click, or
dragging a tile between the grid and the spare "Add tiles" list; resizing only exists with `uniform` off;
tiles pack first-fit, and what a tile shows at each size -- header lines, inline control, a 2-row tile's
body -- comes from `tileView(id, w, h)`; its `titleTail` is a short muted note after the title, e.g. a
1-row Wi-Fi tile 2+ wide shows the band, "Wi-Fi 5 GHz", from `NetInfo`, so the SSID keeps the status
line). The tile layout is the `ControlCenterTiles` singleton (`~/.config/quickshell/control-center.json`),
a ListModel rather than a JS array so a live reorder moves delegates instead of rebuilding them mid-drag.
A new tile = an id in its `allIds` plus a case in QuickSettings' `tileInfo()`/`tileToggle()`, per-size
content in `tileView()` (and its glyph measured into HeaderIcon).
`~/Documents/sichos/control-center-tiles.html` is a sheet of every tile at every size, rendered offscreen
from the deployed config by `~/Documents/sichos/tiles-gen/gen.sh` (deploy first) -- regenerate it after
every Control Center change.

## Media list

"Now playing", its own card, `mediaHost`; as tall as its sources need up to the monitor's bottom edge,
then scrolls; it doesn't shrink while open, `panel._fitMediaList`. It is everything making sound, one
`MediaSourceSlot` per source: MPRIS players, then apps with a live stream and no player. `MediaSource`
joins the two (`AudioInfo.appForPlayer`: the desktop entry's Name against `application.name`, else a
stream's `media.name` starting with the title; they share no other key), with one fader per source over
all of an app's streams. The lead with a cover is a `MediaSourceBanner`, the rest `MediaSourceCard`s, the
fader at the same x on both. A wide cover fills the slot (on the banner the whole card, playbar and fader
over it); a 1:1 one is a sleeve with a `MediaRecord` that spins while playing and on pause stops and
slides half way behind it; no cover is the app's icon, which slides aside for the buttons. Transport
(`MediaCoverControls`) sits on the cover, only while it's hovered. A Steam game is named from its
process's `SteamAppId` (`scripts/steam-game.py`, by PID or, for a stream through pipewire-pulse, via its
client; `scripts/icon-file.py` gives ColorQuantizer a file for a theme icon).

**Lyrics** hang under the lead player's banner or card, in its slot (`LyricsView` in `MediaSourceSlot`, so
the slot's height -- and through `leadHeight` the card's grow-but-don't-shrink sizing -- takes them in like a
taller banner; nothing is drawn, and no room kept, for none found, an instrumental, offline or lyrics off).
`scripts/lyrics.py` asks LRCLIB (`lrclib.net/api/get` by artist, title, album and duration, then `/search`,
preferring time-synced LRC over plain; a title with no artist isn't looked up -- a YouTube video named like
a song would get a stranger's lyrics, nor anything over 20 minutes -- a video or a mix; generic User-Agent) and caches every answer but "offline" in
`~/.cache/sichos/lyrics/` ("none" is retried after a week). The `Lyrics` singleton runs it once per track for
every screen, 400 ms after the metadata settles, and only while the card is open with lyrics on (or the
bar line is on). Synced lines follow `MediaSource`'s position (its Firefox-gap and pause handling), counted on
every 100 ms and re-read on the player's Seeked, the current line kept a third of the way down
(`Theme.dur`-scrolled; a hand scroll pauses that for 4 s); a click on a line seeks there. Plain lyrics just
scroll. The header's "Hide lyrics" / "Show lyrics" link flips `LyricsSettings.shown` and, while on, says
"No lyrics" / "Instrumental" / "Lyrics offline" instead. "Lyrics on the bar" (`LyricsSettings.ticker`,
off by default; the header's "Show on bar" / "Hide from bar" link beside the lyrics one, or Settings > Sound) shows the lead's current synced line the way the Spotify song name is shown: it slides out
of the lead's icon in `NowPlayingButton` (same font, bold `Theme.text`, width following the text up to
`lineMaxWidth`). Unlike the song name it isn't typed: a line every couple of seconds backspaced and typed
in kept the eye on the bar all song, so the old and new line crossfade at once (260 ms, both at full
brightness between them, no movement; looked up 0.1 s early), and while the lead's track has synced
lyrics (`LyricsBar.synced`, not the line being out, so breaks don't reshuffle) the lead's icon goes last in
the row, so the line's width changing only moves empty bar. An empty LRC line (a break) or a pause fades it
out and the slot closes. The song name wins: while `NowPlayingState`'s line is out (a Spotify track change
or resume) the lyric fades out and waits, then fades back in. All of it is one `LyricsBar` singleton so
every screen shows the same line at the same moment; on, it looks up every track.

## Pages

- Bluetooth/Display submenus are hidden BluetoothIndicator/DisplaySettings instances with their own
  `popupId` (`qs-bluetooth`/`qs-display`), `popupAnchor` and `backPopupId`. The Display page's Color row
  opens `qs-display-color`, `DisplayColorPage.qml` over the `MonitorColor` singleton: the picked monitor's
  own preset / contrast / RGB gains over DDC/CI via `scripts/ddc-brightness.py color|vcp`, stored in the
  monitor, nothing saved here.
- Sound (`qs-audio`) is a second MorphContent in QuickSettings.qml (Output and Input up to 150%, with
  their devices).
- Wi-Fi (`qs-wifi`) is `WifiMenu.qml` -- the network list on top, and pinned to the column's bottom edge
  (the page takes its host's full height, sized from implicitHeight so it doesn't feed back) the Hotspot
  row (switch + chevron to `qs-hotspot`, whose back arrow returns to Wi-Fi), DNS (switch: Automatic <-> the
  last provider; chevron opens Settings > DNS) and Network settings; neither is a tile anymore. Quickshell's `WifiNetwork.signalStrength` is 0..1, not
  a percentage.
- The toggle-row popups (HDR, Night Light, Stay Awake, Game Focus) and System Update are also its pages
  (`qs-hdr` etc.) -- its own instances with `backPopupId` set.
- Bluetooth pairing goes through `scripts/bt-agent.py` (a BlueZ agent run by the `BluetoothAgent`
  singleton; nothing else registers one here, so code-based pairing used to fail).
- VPN (`VpnPage.qml`, `qs-vpn`, the VPN tile's chevron) drives Proton's own CLI, which the Flatpak ships
  beside the GUI (`flatpak run --command=protonvpn com.protonvpn.www`, sharing the app's sign-in,
  `settings.json` and server cache): connect (= the last server, from the app's/CLI's logs, so ones
  picked in the app count; fastest if none) / profiles / favorites (a star on any country or server row)
  and recent servers (both in `~/.config/quickshell/vpn-recent.json`) / country → city → server picker
  with search, and the settings `config set` can change (the protocol isn't one -- that stays in the
  app). State still comes from nmcli's active "ProtonVPN <server>" connection, so connections made in the
  app show too. The app's 26 MB `serverlist.json` is summarised by `scripts/vpn-servers.py` (countries,
  then one country's servers on expand).
- Folder Sync (`FolderSyncPage.qml`, `qs-sync`, the Folder Sync tile's chevron; the tap starts/stops
  Syncthing's packaged user unit `syncthing.service` -- `enable --now`, so it starts with every login -- and from boot, logged in or not, where the user has
  lingering on (`loginctl enable-linger`)): requests from other devices (a device to add, a folder offered -- Accept puts it at
  `~/<its label>`, "Elsewhere…" opens Settings > Folder Sync to pick a path), each folder with its state
  and a Pause/Resume, the devices (online / last seen, "Hub" = Syncthing's introducer flag). All of it
  is the `FolderSync` singleton over `scripts/folder-sync.py`, which talks to Syncthing's REST API with
  the API key from its own `config.xml` (`~/.local/state/syncthing` on 2.x, `~/.config/syncthing` on
  1.x; `STHOMEDIR`/`STCONFDIR` point it at a sandbox instance for testing), polled every 2 s while the
  Control Center, this page, launcher Controls or the Settings page is open. Adding folders and
  devices takes text fields, so it lives on the Settings page (see settings-app.md).
- Pen Tablet (`TabletSettings`; the Pen Tablet tile -- its tap opens `TabletPage.qml`, `qs-tablet`:
  display, keep proportions, area size, rotation, pen/mouse mode, pressure range, hide cursor, side-button
  bindings -- and the Display page's per-monitor row, shown while `hyprctl devices` lists a tablet). All
  Hyprland `input.tablet`/`tablettool`/`cursor` options, applied live via `hyprctl eval` and read by
  `hypr/input.lua` on every config load; the active area in mm is computed in QML from the size
  `scripts/tablet-info.py` reads out of the HID descriptor, and stored with it, since a sleeping
  Bluetooth tablet drops off the bus. Button bindings are `scripts/pen-buttons.py`, run while one is set:
  Hyprland can't remap pen buttons, so it grabs the pen's evdev node and re-sends it through a uinput copy
  with the buttons swapped -- the One by Wacom's upper button is an eraser *tool switch*
  (BTN_TOOL_RUBBER), not a button.

`SystemStats` (CPU/RAM/temp) only polls while the main page is open; `VpnStatus` (Proton VPN) while that
or its VPN page is.

## What persists where

Its switches persist: Stay Awake, Silence (with a timed mute's deadline), Night Light on/off + Follow
schedule, and Bluetooth on/off (BlueZ's AutoEnable re-powers it every boot otherwise) in
`~/.config/quickshell/shell-state.json` (`ShellState`); Game Focus in `game-focus.json`; Lid Close (sleep /
screen off when another monitor is connected; `LidSettings`, read by `hypr/keybindings.lua`'s lid binds on
every close) in `lid-close.json`; the pen tablet in `tablet.json`; DNS (Automatic = the network's servers, opportunistic
DNS over TLS -- no Off, Automatic already falls back to plain -- or a provider: Mullvad, Cloudflare, Quad9, AdGuard,
Google with their blocking levels, or a custom hostname, DNS over TLS required; DNSSEC switch = `yes` with a provider,
`allow-downgrade` with Automatic; DNS over HTTPS switch (a provider only): systemd-resolved has no DoH, so `dns.py`
runs dnscrypt-proxy (packages.txt) as the transient user unit `sichos-doh` on 127.0.0.1:5300 with the provider as
static sdns:// stamps, and the connections point at `dns+udp://127.0.0.1:5300` (NM refuses `IP:port`); `DnsSettings` + `scripts/dns.py`, set per connection and re-applied as networks
connect -- NM's global DNS silently drops `dns+tls://` over D-Bus; a provider is checked with a TLS handshake on 853
before anything changes, since strict DoT to an unreachable resolver means no DNS at all; the connections it changed
are listed in `~/.local/state/sichos/dns-connections`) in `dns.json`; Now playing's lyrics and the bar line
(`LyricsSettings`) in `lyrics.json`; QD-OLED text strengths (`OledText`, read by `oled-text/`'s `launch`) in `oled-text.json`; Dictation (`Dictation`, read by `scripts/dictation.py` on every press) in
`dictation.json`; HDR in `hdr-monitors.json` (re-applied
after every Hyprland `configreloaded`, which resets monitor rules). Everything else is kept by its own
owner (NetworkManager, WirePlumber, power-profiles-daemon, systemd-backlight,
`hyprsunset.conf`/`hypridle.conf`, `monitors.lua`, Syncthing's own `config.xml` for Folder Sync). A new setting needs the same.

Night Light's schedule is run by `ShellState._checkScheduleBoundary`, not hyprsunset: `hyprsunset.conf`'s
profiles are commented out (the shell still reads and writes their times), because hyprsunset fires any
profile it loads, Follow schedule off or not.

## Screen Recording

`scripts/screen-record.py` (`toggle`/`start`/`stop`/`pause`/`options`) does all of it: picks the target (the monitor
under the pointer by default; Settings' "Choose" = slurp -o: a click picks a monitor, a drag a region, Esc
cancels), runs gpu-screen-recorder (VAAPI, desktop/mic mixed into one track), and sends the "Recording saved"
notification with a thumbnail and Open / Show in folder (FileManager1.ShowItems). It runs as a detached
supervisor, never under the shell: every deploy hot-reloads quickshell, and a recorder that dies with a QML
`Process` leaves an mp4 without its moov atom. The supervisor writes `$XDG_RUNTIME_DIR/sichos-recording.json`
(its own pid -- `stop`/`pause` signal it -- start/pause times, `capture`, the recorded box `rect`, where the pill
and border go) and removes it at the end; `ScreenRecord.qml` only watches that file and calls the script.
Callers: SUPER+R (`toggle --here`: the pointer's monitor at once, whatever Settings' area says; straight to
the script, so it works with the shell down), SUPER+SHIFT+R (`options`, below), the Control Center tile
`record` and the launcher's Controls entry (both follow the area setting and close themselves first),
`RecordingControls.qml` (a pill with the time, the file's real size and bitrate, what it encodes with --
codec · encoder · fps · quality, from the state file -- Pause/Resume, the recorded mic's mute -- the chosen one
by its node name, else the default -- when the recording takes the mic, and Stop; the left part is a button
that opens the settings panel, below) and
`RecordingIndicator.qml` right of the clock (red dot + time, only on bars outside `rect`: the bar is in the
video and can't take the rule below).

**The red frame (`RecordingBorder.qml`, four 3px strips) and the pill are on the recorded screen and not in
the video.** Both use layer namespace `sichos-recording`, which `hypr/window_rules.lua` gives `no_screen_share`.
What that rule does depends on the capture, all checked live on Hyprland 0.57.2:
- **Workspace capture** (`hyprland-workspace-image-capture-source-v1`, mode "everything" = windows plus bar and
  wallpaper) renders the scene afresh and *skips* such surfaces (`Renderer.cpp`'s `shouldRenderContent`). This
  is how a monitor is recorded: gsr `-w portal`, and xdg-desktop-portal-hyprland ≥ 1.5 shares a workspace this
  way. No dialog: `hypr/xdph.conf` makes `scripts/screen-record-picker.py` xdph's picker; it answers a one-shot
  request file the script writes (≤ 5 s old) with the workspace's id and hands every other app's request to the
  stock `hyprland-share-picker`. xdph reads `xdph.conf` only when it starts: after it changes, `systemctl
  --user restart xdg-desktop-portal-hyprland` (or log in again).
- **Monitor capture** (screencopy: grim, a browser's screen share, a portal "monitor") copies the finished frame
  and paints such surfaces as black boxes. (One full-screen frame surface blacked out the whole monitor; hence
  strips.) Hyprland has no "hide from the recording, show to screenshots": both come from the one flag, and
  every layer (Overlay and Top included, checked with a magenta test layer) is drawn in a workspace capture
  without it. So the Print keys run HyprQuickFrame through `screen-record.py without-ui`, which hides the pill,
  frame and panel (IPC `screenrecord hideUi`/`showUi`, `ScreenRecord.uiHidden`) while it's open -- its live
  view and its grim both see the screen as the video does. Any other screencopy (a browser sharing the
  screen, a bare `grim`) still gets the black boxes.
- **KMS capture** (gsr `-w <monitor>` / `-w region`) reads the scanout buffer and ignores the rule.

So a monitor recording follows a *workspace*: each switch on that monitor (socket2 `workspacev2` & co.) ends a
segment and starts one for the new workspace, as does pause/resume; segments go to a hidden
`.<name>.partial` folder beside the output and are joined with ffmpeg's concat demuxer (`-c copy`) at the end.
Each switch loses ~0.3 s (the portal's start). Scratchpads (special workspaces) are not in the video. A region
stays on KMS (a portal region is a monitor capture, black boxes included), with its frame and pill just outside
it (`place_border`, `place_controls`: below/above/right/left on its monitor, else another monitor). If the
portal path fails, the monitor is recorded over KMS and the pill goes to another monitor. Our own portal
stream would light the privacy pill (`PrivacyState`) in the recorded bar; it skips gpu-screen-recorder's
reader while `ScreenRecord.state.capture` is "portal".

**One bar, before and during a recording** (`RecordingControls.qml`, like macOS's Screenshot toolbar or the
Snipping Tool bar): **SUPER+SHIFT+R** runs `screen-record.py options`: a running recording stops; otherwise
it brings the bar up *idle* (`ScreenRecord.armed`, IPC `recordoptions open <monitor>`) on the pointer's
monitor at the spot the recording will put it -- "Ready", a button with the saved codec · encoder · fps ·
quality, Desktop / Mic / Camera buttons, Record and close, the settings open below -- or, the IPC call
failing (shell down), records that monitor at once. Record (or Enter) turns the same bar into the status in
place (a monitor recording keeps it up; Choose… hides it for slurp and brings it back as the region's
status); SUPER+R skips the idle state. The bar's settings *are* the settings, as the capture toolbars of
other systems are: every change is saved to `screen-recording.json` at once (the same `ScreenRecord.settings`
the Settings page edits) and is what SUPER+R uses next. Rows: Area (this screen / Choose… = slurp), Audio,
Microphone (only with mic audio; `gpu-screen-recorder --list-audio-devices` minus the `.monitor` outputs, the
names gsr takes for `-a`), Quality, Bitrate (only with Custom), Pointer; under "More options" (stays as left,
`showOptions`): Format, Codec, Encoder (GPU = VAAPI / CPU), Frame rate, Save to. Up/Down move, Left/Right
change, Enter records (on Save to: edits the path), Esc closes; the idle bar takes the keyboard
(`Exclusive`). Record also passes the choices as flags, so a start can't beat the JsonAdapter's write. Format, codec, encoder and quality limit each other
(`ScreenRecord.fixed()` in QML, `normalized()` in the script), as gsr 6.2 behaves on the 780M: CPU is H.264
only, WebM is AV1 only, and Custom bitrate isn't AV1 -- AV1 VAAPI ignored `-bm cbr` (4000 and 16000 both
~2 Mbit/s; 40000 aborted gsr, no moov).

The bar's **Desktop / Mic** buttons: idle they pick the Audio setting. Recording, a source that's in the
file mutes *in the recording only* -- they mute gsr's own PipeWire capture streams (`gsr-default_output` =
desktop, the other `gsr-*` = mic; checked: the stream showed MUTED, the speakers untouched), applied again
when a portal segment restart makes new streams, and work over KMS too; a source that isn't in the file is
added live (a new segment) where that's possible, else the button is dimmed. **Camera**
(`settings.camera`, saved) shows `RecordingCamera.qml`: the default camera (QtMultimedia) in the bottom-right
corner of the recorded monitor or region, also as a preview while the bar is idle. gsr records one video
source, so the camera is a surface the capture draws (no border; when the pointer reaches it, it jumps to the other bottom corner), in its own namespace
`sichos-recording-camera` -- not `sichos-recording`, whose `no_screen_share` would leave it out (checked: it
is in the video). The camera device is open only while it shows. Hovering the bar's camera button opens a
small box standing for the screen, its four edges and two diagonals drawn as lines: click one and the webcam
jumps between the two corners it joins (`settings.cameraJump`, saved); on the top corners of a monitor
recording it stays clear of the bar.

The bar's **up/down arrow** moves it between the top and the bottom of the screen (`settings.barBottom`,
saved; the settings and the camera menu then open upward). Only where the bar sits on the recorded monitor
itself (idle, or a workspace capture, which leaves it out); next to a region it stays where
`place_controls` found room outside the region, and the arrow is hidden.

The rows are `RecordingSettingsRows.qml`; while a recording runs (`live`), the bar's codec · encoder · fps · quality button
opens them; size and bitrate stay beside the time.
There they split into **Now** -- Pointer, Audio (Desktop / Mic / Both), Microphone, Quality and Bitrate, which
`screen-record.py live` (a request file + SIGUSR1 to the supervisor) applies by starting a new portal segment
with them, ~0.3 s skipped, like a workspace switch -- and **Fixed for this recording**: codec, format, fps,
encoder, area and folder are set once the encoder runs (the join copies the streams, so they must match). Those
rows show the recording's own values (from the state file) and are locked -- disabled, not clickable: the bar
changes the recording, not the next one (that's SUPER+SHIFT+R or Settings). Unavailable choices in the Now rows
(None audio, Custom on AV1) are shown disabled too (`Segmented`'s `disabled` option), not hidden.
Quality/bitrate joins were checked on full-screen noise: H.264/HEVC's header (SPS) differs per bitrate and
preset -- HEVC's level even moved 150 → 153 -- and the joined file keeps the first one, but gsr repeats
SPS/PPS(/VPS) at every keyframe, so decoders switch at the join: cbr 8000 → 40000 → very_high → 8000 joined
with no errors in ffmpeg (software and VAAPI) or mpv, every frame kept, and the per-second rate following
each part (HEVC 8 → 39 → 147 Mbit/s through `live`). AV1's header doesn't change; Custom isn't offered live
on an AV1 recording (AV1 keeps to no bitrate here, and the codec can't change). Not live: between no audio and some (the parts'
streams would differ and concat -c copy fails), and nothing over KMS (a region: one recorder for the whole
file) -- those rows are locked too. Checked live: pointer off then Desktop → Both gave three parts
joined into one file with one stereo AAC track. Changes there are saved too. The panel opens
below the pill, or above it when the pill sits above a recorded region (so it doesn't reach into what KMS
records); beside a region a tall panel can still overlap it.

**Bitrates, what's real.** The quality presets are gsr's default constant quality (QP, variable frame rate):
their bitrate follows the screen -- on a near-still 1920x1200 desktop "medium" measured 3.4 Mbit/s and
"very_high" 0.6 -- so neither the card nor Settings offers a number for them. Custom is constant bitrate
(`-bm cbr -q <kbps>`), measured at 95-97% of the target for H.264 and HEVC (12000 → 11.6 Mbit/s in the file);
the card's "about N MB a minute" is that rate plus the audio's nominal 160 (AAC) / 128 (Opus) kbps. While
recording, the pill shows the file's real size and rate: it sums the segment files in the state's `parts`
folder every 2 s and takes the growth over the last few samples (it read 11.6 Mbit/s for that recording).

Settings (area, audio, mic, format, codec, encoder, quality, bitrate, fps, pointer, folder, showOptions, camera, cameraJump, barBottom) are `ScreenRecord`'s JsonAdapter in
`~/.config/quickshell/screen-recording.json`, edited on Settings > Apps > Screen Recording and read by the
script at each start; files go to `~/Videos/Recordings` by default, named like the screenshots
(`recording-YYYY-MM-DD_HH-MM-SS.mp4`).
