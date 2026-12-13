# Dictation

Split out of `CLAUDE.md` -- read that first (deploy/test workflow, UI style, the change checklists). Same
rules as there: keep this in step with the code.

Hold SUPER+H, speak, let go: what was said is typed into the focused window. A quick tap starts it
instead, and another tap stops it. Recognition is local (Whisper through faster-whisper, on the CPU), so no
audio leaves the machine. One name everywhere: **Dictation** (Settings > Apps > Dictation, the launcher's
Controls, the Shortcuts page). No Control Center tile yet.

## Pieces

- `quickshell/scripts/dictation.py`: everything that does work. Its header is the reference: commands,
  STATE's keys, modes, output. The client half (`press`/`release`/`toggle`/`cancel`/`setup`/`info`) is
  stdlib-only under the system python. The daemon half (`serve`) runs under the engine's venv, detached
  (setsid), so a quickshell hot-reload doesn't kill it and the model stays loaded between presses. It loads
  the model on a press, in parallel with the recording. It exits after 10 idle minutes, which frees its
  ~0.5-1 GB.
- `Dictation.qml` (singleton): watches STATE (`$XDG_RUNTIME_DIR/sichos-dictation.json`) and owns the
  settings' JsonAdapter (`~/.config/quickshell/dictation.json`: model, language, mode, output, mic; the
  script re-reads it on every press). It also lists mics (`pactl`, minus `.monitor`s) and runs
  `dictation.py info`.
- `DictationOSD.qml`: the overlay, in the OSD card style at the bottom of the focused monitor. While
  listening it shows a 15-bar mic-level meter, then "Transcribing…", then the text. It also shows setup
  progress and errors. It is a layer surface with `WlrKeyboardFocus.None` and an empty input mask, so the
  target window keeps focus and clicks pass through.
- `SettingsDictation.qml`: the section in Settings > Apps (`dictation` in `SettingsState.pages`).
  `SettingsAppsPage` only holds a Loader for it.
- `hypr/keybindings.lua`: the bind (see "The key" below).
- Mic: `parecord --client-name=Dictation`, so the bar's privacy pill names it (checked: the stream's
  `application.name` is "Dictation").

## Engine choice (measured on the Ryzen 7 8840HS / 780M laptop)

- Fedora's `whisper-cpp` package is only `libwhisper`/`libggml` built against HIP (ROCm, which doesn't
  officially support the 780M's gfx1103), with no CLI. Using the GPU would mean a hand build (Vulkan).
- faster-whisper (CTranslate2, int8, 8 threads), timed on real 7-12 s utterances:

  | Model | Time | Accuracy |
  | --- | --- | --- |
  | base | ~0.7 s | Ukrainian came out as Russian |
  | small | ~1.5 s with a fixed language, ~2.1 s with auto | Ukrainian and English right; the default |
  | large-v3-turbo | 17-33 s on the CPU | not offered |

  Medium is offered for accuracy, but it is slow.
- The venv uses `python3.14` (`packages.txt`). faster-whisper imports PyAV, which has no wheel for Fedora's
  default 3.15 and won't build without ffmpeg-devel. Setup (first press, or Download in Settings) makes
  `~/.local/share/sichos/dictation/venv` and pip-installs the pinned `faster-whisper` into it. It then fetches
  the model from Hugging Face (the `Systran/faster-whisper-*` CTranslate2 conversions) into `models/<name>/`,
  with byte progress in the overlay. Nothing about this is in install.sh.
- "English or Ukrainian" (auto) runs `detect_language` and takes the likelier of `en`/`uk`. Whisper's own
  99-way detection misfires on a few seconds of speech: base heard Ukrainian as Russian, and synthetic clips
  came back as Persian or Latin. "Any language" leaves it to Whisper. Detection costs ~0.9 s, one extra
  encoder pass, so a fixed language is faster.

## The key (checked with a uinput keyboard, since wtype's virtual keyboard doesn't trigger binds)

- No release bind fires when SUPER comes up before H. That covers `SUPER + H` release, and bare `H` or
  `Super_L` with `ignore_mods`. In that order it simply kept listening. Key repeat, though, stops at the
  first of the two releases, in either order.
- So the press bind is `repeating`, and each repeat re-arms a one-shot `hl.timer`. When the repeats stop,
  the key is up: after `repeat_delay + 200` ms on the first press, `3000/repeat_rate + 80` ms after that.
- With key repeat off (`repeat_rate` 0 in keyboard.json) no repeats come, so a hold ends after
  ~0.8 s. Tap-to-start/tap-to-stop still works.
- A bare-`H` release bind (`ignore_mods`, `non_consuming`, enabled only while held) makes the usual H-first
  order instant. Whichever fires first ends it.
- The script tells tap from hold: a release within 0.35 s latches it (mode "auto").

## Output

- "Typed in" (default): `wtype -- text`. Checked with Ukrainian and English in kitty and a GTK entry
  (zenity).
- "Pasted in": `wl-copy`, then Ctrl+V, or Ctrl+Shift+V for terminal classes (`TERMINALS`). wtype must
  release the modifiers with `-m`, or kitty ignored the key.
- "To the clipboard only".
- Text is never typed while the key is still down. Checked the hard way: a missed release plus a timeout
  typed the text's r/e/. as SUPER+R, SUPER+E and SUPER+PERIOD, starting a recording and opening Files.
  After 10 s it copies to the clipboard instead.
- Dictating again into the same window (address + pid) within 5 minutes puts a space first, or the
  sentences run together.

## Testing without speaking

- Make a null sink plus a remapped source (`pactl load-module module-null-sink sink_name=dict_test`,
  `module-remap-source master=dict_test.monitor source_name=dict_test_mic`) and set `"mic": "dict_test_mic"`.
  `paplay --device=dict_test` a real recording into it, and unload the modules afterwards.
- For the key, use a small uinput keyboard (`/dev/uinput` has a user ACL here) that presses 125 (Super) and
  35 (H) in either order.
- Keep `"output": "clipboard"` until the release path is proven.
- Check that nothing else (a polkit dialog) has taken focus before typing tests.
