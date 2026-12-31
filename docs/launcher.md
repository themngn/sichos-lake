# Launcher, pickers and wallpaper

Split out of `CLAUDE.md` -- read that first (deploy/test workflow, UI style, the change checklists). Same rules as there: keep this in step with the code.

- **`Launcher.qml`** (by far the largest file): the SUPER+Q app launcher/menu (SUPER+SHIFT+Q opens it straight into Apps; both go through `scripts/open-launcher.sh`, which starts quickshell first if it isn't running), including
  its Settings and Startup Apps folders. One card with a fixed top edge that grows downward: a large
  search field, then a category rail (Suggested = the root mode: recent apps from
  `~/.config/quickshell/launcher-recent.json`, a few controls, every app; Apps; Games = Steam
  titles, `folder:games`; the phone; Controls = every Control Center switch, same calls as
  QuickSettings' `tileToggle`, plus the power profile; Session = power actions + the reloads;
  Settings — Tab/Shift+Tab cycle it; Hotspot/VpnStatus/FolderSync poll while Controls show, via
  `ShellState.launcherControlsShown`), the list, and a detail pane (open by default; the
  header's info button or Ctrl+I hide/show it) whose action buttons (`actionsFor`/`runAction`;
  Ctrl+H hide, Ctrl+F add to folder) replaced the old app/plugin submenus. ← moves the arrows to the
  rail (`railFocus`: ↑/↓ open each category, →/Enter/Esc/typing return to the list); the text field
  keeps the real focus, and folders are still Enter in, Backspace/Esc out. The
  current mode is a chip in the search field, and typing inside a category searches only it
  (`scopeItems`); only Suggested searches everything (`allItems`), with a calculator row on top when the query
  is a sum (`calculate()`, a small parser, never eval; Enter copies) or `rand 1 30` (`randomFor()`,
  inclusive, stable until the query changes), and a web search row last. Not a sum, the same row can be a
  quick answer (`QuickAnswers` singleton, `rowsFor()`; Enter copies with a "Copied" flash on the row, then
  closes): unit conversion, local and always on ("5 km in mi", "70 f to c", "3.5 gb to mib", "2h30m in
  minutes", "5ft 11in in cm", "5 км в м": length, mass, temperature, volume, area, speed, data, time; split
  at the *last* in/to/=/as/→ whose right side is a unit, so "10 in in cm" works; "m" is metres or minutes
  by the other side; numbers in Settings' Number Format, copied without the thousands separator), and
  three online ones, all off with Settings > Apps > Search & Launcher's "Online answers"
  (`~/.config/quickshell/quick-answers.json`): currency ("100 usd to uah", "50€ in zł", "$20 = грн"),
  converted locally from `~/.cache/sichos/fx-rates.json` -- open.er-api.com (ECB/frankfurter has no UAH),
  refreshed by `scripts/quick-answer.py rates` when a currency query finds it older than 8h (one try per
  10 min), used as is offline, its date on the row; translation ("tr hello to uk", "en>uk good morning",
  "tr доброго ранку" -- no target means Ukrainian, or English for Cyrillic; a trailing "to xx" counts only
  for a known language, so "tr how to cook" stays whole) via MyMemory; definitions ("define serendipity")
  via dictionaryapi.dev, Ukrainian words via en.wiktionary's REST definitions (English glosses only:
  uk.wiktionary has no such endpoint). Translate/define run the script once per query after a 500ms
  pause (results kept by query for the session); `QuickAnswers.request()`, called on every root query
  change, returns at once for anything that doesn't match one of these patterns, so a plain search never
  starts a process or touches the network (checked by watching quickshell's children while typing).
  Privacy: each matched query's text (and the machine's IP) goes to that service -- MyMemory keeps
  submitted text as translation memory; Google's unofficial `translate_a` endpoint would translate
  better but was passed over as undocumented. A YouTube video link (watch, youtu.be,
  shorts, live, music.youtube.com) pasted into Suggested replaces the results with a downloader
  (`ytItems`, `YtDownload` singleton, `scripts/yt-download.py`): Audio Only, Download Best Quality
  (highlighted first; downloads straight away -- H.264 up to 1080p via `-t mp4`, AV1 above it), each
  quality the video offers (2160p60, 1080p, ...) with its codecs and size range on the row, and Open in
  Browser, while the detail pane previews the video (thumbnail, length, channel, views). Enter on a
  quality or Audio opens `ytcodec` (`ytCodecItems`, the query stays the link, Esc returns to the row):
  H.264 / VP9 / AV1 at that height with sizes, or MP3 / M4A / Opus (the last two copied, not
  re-encoded); presets are `<height>:<avc1|vp9|av01>` and `audio:<fmt>`. Enter on Best works before the `probe`
  (`yt-dlp -J`, ~2s, once per URL) answers. A download runs detached (`get`), so a shell reload
  doesn't cut it off, into `~/Downloads` as "title [id] 1080p AV1.mp4"; progress is a JSON file per job under
  `$XDG_RUNTIME_DIR/sichos-ytdl/jobs/`, polled with `status` only while the launcher shows the link,
  and shown on the row and as a bar on the thumbnail; start/done/failure are notifications (done
  offers Open / Show in Folder). A finished row's Enter opens the file. Settings > Date, Time &
  Language (`TimeRegion`) shows names and samples, never locale codes: time zones by city
  (`scripts/timezones.py`), Language and Region from every Fedora langpack (`scripts/locale-catalog.py`,
  dnf file lists + iso-codes names; a pack that isn't installed is installed via `pkexec dnf` when
  picked), and Date Format / Number Format / Currency each on its own (LC_TIME / LC_NUMERIC /
  LC_MONETARY); a new Region only moves the ones still following the old one. While the paired phone is
  connected, the rail has an entry named after it right under Apps (not inside it, so SUPER+SHIFT+Q's Apps view stays PC-only): the phone's launcher apps with their icons (`PhoneApps` singleton ← `sichlink apps`,
  ~5s since the phone draws every icon, so the last list is cached in `$XDG_RUNTIME_DIR` and refreshed
  on each open; searched locally inside the folder; in a global search always after every PC result, whatever
  their rank, with a phone badge on the icon). Picking one
  runs `PhoneMirrorState.launchApp`: starts or shows the mirror and `phone-mirror.sh launch <pkg>`
  (resolves the launcher activity over adb; on a locked phone it waits behind the keyguard until the
  mirror's wake loop unlocks it).
- **`ClipboardPicker.qml`** (SUPER+SHIFT+V, cliphist history with image thumbnails) and
  **`EmojiPicker.qml`** (SUPER+PERIOD, Android-style grid with category tabs, Recent and per-emoji
  remembered skin tones in `~/.config/quickshell/emoji-recent.json`) are separate windows on a shared
  `PickerWindow.qml` (the launcher's card + search field), deliberately not launcher folders. IPC
  targets `clipboard`/`emoji` (`toggle`, `close`). They replaced fuzzel pickers — fuzzel's fcft
  can't render Fedora's COLRv1 Noto Color Emoji at all.
- **`WallpaperPicker.qml`** (SUPER+SHIFT+W, IPC target `wallpaper`): full-screen gallery of
  `~/Pictures/Wallpapers` (plus the deployed `~/Pictures/wallpaper.jpg` unless the folder has a copy),
  the highlighted one previewed full screen behind a carousel; Enter applies. `scripts/wallpaper.py`
  (`list`/`set`/`restore`) makes cached thumbnails (`~/.cache/sichos/wallpaper-thumbs`), sets it
  through hyprpaper's IPC and remembers it as the symlink `~/.local/state/sichos/wallpaper`, which
  `hyprlock.conf` reads; `autostart.lua` and `dpms-restore-after-resume.sh` call `restore`. The
  deployed `wallpaper.jpg` is never overwritten (it's update.sh's). The palette follows the wallpaper
  ("Match colors", C; `wallpaper.py colors on|off`): `Theme.qml`'s colors are re-tinted in OKLCH (same
  lightness, hue moved onto the wallpaper's accent, chroma scaled and capped) into
  `~/.config/quickshell/theme-colors.json`, which `Theme.qml` watches with its literals as fallback,
  and `~/.local/state/sichos/hyprlock-colors.conf`, which `hyprlock.conf` `source`s. The default
  wallpaper gives the literals back exactly -- **a palette change in `Theme.qml` must also go into
  `wallpaper.py`'s `BASE`**. Not followed: hyprtoolkit.conf, prompt.toml, SDDM, hyprquickframe.
  `BarScrim.qml` (a click-through bottom-layer strip, 14 bar heights, shown by `Bar.qml` only while
  the bar is transparent) shades the bar only where the wallpaper behind it is bright: `wallpaper.py`
  renders one shade per monitor (the wallpaper's own colour darkened; cover-cropped like hyprpaper, per column just strong enough
  for ~5:1 with white text, zero over dark areas, blurred, eased out downwards), listed under
  `barScrim` in `theme-colors.json`; a monitor without one asks for `wallpaper.py scrim`.
