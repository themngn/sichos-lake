# Phone mirror and sichlink

Split out of `CLAUDE.md` -- read that first (deploy/test workflow, UI style, the change checklists). Same rules as there: keep this in step with the code.

- **Phone mirror** (bar widget `PhoneMirror.qml`, `PhoneMirrorState.qml`, per-screen
  `PhoneMirrorPanel.qml`, `scripts/phone-mirror.sh`; SUPER+X show/hide, SUPER+SHIFT+X disconnect): a
  real scrcpy Hyprland window (pinned, docked to the left or right monitor edge, styled by spawn rules)
  plus quickshell surfaces lined up with it — loading card, controls card underneath, collapsed edge
  tab, "type your PIN" and "screen off" cards. Collapse slides the window past every monitor's outer
  edge, then unpins it: Hyprland pulls an off-screen window back on-screen whenever it moves it between
  workspaces, and pinned windows get moved on every switch (a hidden special workspace fails the same
  way). Expand re-pins it while still off-screen, then slides it in. Rendering the phone *inside*
  quickshell was also evaluated (scrcpy `--v4l2-sink` → QtMultimedia `Camera`): the video works, but
  input would need a custom scrcpy control client. A test viewer that falls back to the default camera
  opens the real webcam — always select the loopback device explicitly. The script's header comments
  record the Android-side findings (fingerprint "alternate bouncer", what keeps the PIN pad awake).
  The script pins one adb serial (USB if plugged in, else `sichlink adb-serial`) since one phone shows up
  as several adb entries; `phone-mirror.sh shell …` is how PhoneMirrorState's own long-lived `adb shell`s
  (PIN relay, power watch) get that same serial. Locked phone: the wake loop types a saved PIN once
  the PIN pad is up (login keyring, `secret-tool … sichos phone-pin`, handed over on stdin, never argv
  on the PC; saved by the PIN card's "Remember on this PC" only after it really unlocks, forgotten
  after one rejection to stay clear of Android's lockout, Forget on the Phone page), else the
  card relays typed keys. If the mirror found the phone locked, closing it (not hiding) locks it again
  (KEYCODE_SLEEP locks at once, unlike POWER). The wake loop starts with `open` (in parallel with
  scrcpy starting) and reports state 2 while unlocking: PhoneMirrorPanel's opaque lock cover hides
  the lock screen (put up early from sichlink's last lock state, so it doesn't flash by during the
  slide-in), steps PIN dots, and on unlock pops the lock open and slides off; the loop already
  counts the PIN pad closing as unlocked, ~1s before the keyguard finishes. The phone-side loop is
  one single-quoted string — an apostrophe in its comments once broke it. `open` gets its serial
  from `sichlink connect` (fresh, not the daemon's cached one). A fresh window on an awake, static
  phone stayed grey (no frame after the first); the first `expand` sends the sichlink app's NUDGE
  broadcast (invisible 1px overlay) a second in. The phone can ask for the mirror (app button / QS
  tile → `{"event":"mirror"}` on `sichlink watch` → `Sichlink._event` opens or expands it). So the phone in hand stays behind its fingerprint;
  only the mirror unlocks it — unlike Extend Unlock (below), which is the optional "always unlocked
  near this PC" mode. Controls card, left to right: side swap/collapse, PC
  audio | volume rocker | back, home, recents | power | close, collapse/swap, with dividers between the
  groups. The card is only as wide as the phone (~494px on a 1200px screen), so `buttonWidth` narrows the
  buttons to fit nine slots. In landscape (`wide`) the card is as wide as the landscape window: the volume
  rocker becomes two buttons side by side and `buttonSpacing` spreads the buttons evenly (max 48px). Volume: one slot split up/down; click = one step, hold = repeat
  (`PhoneMirrorState.startKeyRepeat`: one `adb shell` loop on the phone, killed on release — killing
  the local adb client ends the remote loop, checked with `ps` on the phone), mouse wheel = one step per
  notch. Power: click = KEYCODE_POWER (26), long press = `input keyevent --longpress 26` (power menu);
  `PhoneMirrorState.key(code, longPress)` → `phone-mirror.sh key [--longpress] <code>`. Every key is an
  `input keyevent` on the phone, ~0.3s each. Landscape apps: the power watch (one `adb shell` loop, 1s) also reads the
  display's current size (` cur=WxH` in `dumpsys window displays`; wider than tall = landscape —
  not the first `mDisplayRotation`, a config override that stayed ROTATION_0 with a game sideways); `PhoneMirrorState.geom` is the
  window size for the current orientation (portrait = full height; landscape = 60% of the screen's
  width), applied by `phone-mirror.sh layout` (resize + re-dock) or on `expand` if it turned while
  hidden, and every PhoneMirrorPanel surface sizes from it — the controls card and tab sit at
  `controlsTop`, right under the window, not anchored to the screen bottom. In landscape only (portrait always
  takes the full height), a grip on the window's inner bottom corner (its own overlay layer surface,
  frozen in place while dragged so the drag's coordinates don't move under it) scales the mirror:
  `PhoneMirrorState.setShare` stores its share of the screen width (0.3 up to edge to edge;
  double-click = `toggleMax`, largest size and back) in
  `~/.local/state/sichos/phone-size.json`; while held, `layout … fast` resizes at ~25fps with window
  animations off, and the release's normal `layout` puts the spring back.
- **Phone** (`Sichlink.qml` singleton, `PhonePage.qml` = Control Center page `qs-phone`, tile id `phone`):
  front end for the sichlink daemon — a separate repo (`~/Work/sichos/sichlink`, see its README: Android app + Rust
  `sichlink` daemon/CLI, `systemd --user` unit `sichlink`) that pairs phones over TLS, connects wireless adb
  on demand only (the mirror's `sichlink connect` turns wireless debugging on; PhoneMirrorState keeps a
  `sichlink adb-hold` running while the mirror or its audio is up; ~30s after the last hold the daemon
  disconnects and turns wireless debugging off again, unless the app's "Keep on" is set; display mode
  connects and holds it the same way — so `adb` reads `idle` most of the time, and phone-mirror.sh
  commands that don't need adb skip the serial lookup, or a status poll would bring adb up), reports the phone's lock state, and can wake/unlock it (optional
  Extend Unlock mode: the app holds an RFCOMM link so the PC counts as a connected trusted device). One
  tile for everything phone: label = the phone's name, subtitle = mirror state or `Sichlink.stateText` plus battery,
  click (or chevron) opens the page; a 2-row tile adds the state line (lock · adb ·
  Bluetooth), no buttons. The old separate "link" (Phone Link) tile id is gone —
  `ControlCenterTiles._fill` maps a saved one onto "phone". The page: header switch = the daemon
  (`systemctl --user enable/disable --now`), a card for the paired phone (a phone-shaped preview of its
  wallpaper at its real screen ratio, battery, chips;
  Unpair -- battery/wallpaper/screen size come from sichlink's `battery`/`wallpaper` messages, the
  wallpaper as a JPEG under `$XDG_RUNTIME_DIR` reloaded on `wallpaper_rev`), a Mirror section (explicit
  actions, no toggle: Start mirror, then Show/Hide + Stop; phone audio while open, saved PIN --
  Set/Change typed on the page via `ShellState.keySink`, stored by `phone-mirror.sh store-pin` without
  verification -- and Forget, dock side), a Display section (`Sichlink.setDisplay` → `sichlink
  display on|off`: the phone as an extra monitor -- a Hyprland headless output `SICHLINK-1` streamed
  to the app, touch = mouse; implemented in the sichlink repo, needs `wf-recorder`; `display on`
  blocks until the phone shows it, up to a minute while it waits to be unlocked), a Drive section
  (`Sichlink.setDrive` → `sichlink mount|unmount`: the phone's storage at `~/Phone` via sshfs over
  sichlink's own TLS, no adb, works locked; the daemon remounts it whenever the phone is back, so
  `mount`/`mounted` in the watch stream are "set up" vs. "there now"; Open runs nautilus directly,
  since `inode/directory`'s default can be anything -- VS Code had it here; needs `fuse-sshfs`), a
  Notifications section (the daemon shows the phone's notifications as ordinary ones through
  Notifications.qml's server; `sichlink notifications on|off|mute|unmute <pkg>|allow`: the
  on/off switch, an "Allow" row when the app lacks notification access -- granted over adb --, and a
  "Choose" list of every app that has sent one with a switch each, settings kept per phone by the
  daemon; a toast click invokes the "default" action = open it on the phone + the mirror), other
  phones to pair (shows the code) or unpair. Without the daemon the
  page still offers the mirror (USB). State is streamed from `sichlink watch` (JSON lines, no polling;
  retried every 3s while the Control Center is open, 30s otherwise, when the daemon is down); `{"event":
  "mirror"}` lines (the phone asked) open/expand the mirror. Not deployed by `install.sh` yet; the
  binary lives in `~/.local/bin`, which isn't on quickshell's PATH (inherited from Hyprland), so
  `Sichlink.cmd()` and `phone-mirror.sh` look there explicitly.
