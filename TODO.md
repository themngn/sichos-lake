# Known issues / possible improvements

Things that are worked around rather than properly fixed, kept here so the workaround doesn't
get mistaken for the real fix later.

## Bar goes fully opaque under HDR (workaround, not a real fix)

**Priority:** low. **Complexity:** medium (needs isolating which layer — Hyprland, Qt Quick, or
the driver — actually owns the bug before a real fix is possible).

**Where:** `quickshell/Bar.qml`, `hdrActiveHere` / the `color:` binding.

**Symptom:** on a `bitdepth=10` (HDR, see `HdrSettings.apply()`) output, the bar's Wayland
surface bands/noises constantly whenever it isn't fully opaque. Confirmed live:
- `alpha=0` ("transparent", the bar's normal empty-workspace state) — bands.
- `alpha=1/255` (tried as a "still see-through" compromise) — bands *worse* than `alpha=0`.
- `alpha=0.8` (the normal "workspace has windows" state) — not explicitly confirmed clean or
  banding, just never reported as a problem.
- `alpha=1.0` — clean, no banding.

**Current workaround:** whenever HDR is active and selected for a monitor, the bar is forced
fully opaque on that monitor regardless of workspace state — same as the existing
`ShellState.transparencyOpaque` toggle. This gives up the "floats over the wallpaper on an
empty workspace" look, but only on HDR-enabled monitors.

**Why this isn't a real fix:** it never identified the actual mechanism. Open questions:
- Is this a Hyprland/wlroots bug (its GPU composition/blend path mishandling alpha blending
  into a 10-bit framebuffer), a Mesa/driver issue, or something Qt Quick's renderer does
  wrong when targeting a 10-bit surface?
- Does the same banding happen with *any* other semi-transparent layer-shell client under HDR
  on this machine (e.g. a test with `alacritty --opacity`), or is it specific to Quickshell/Qt
  Quick's rendering path? That test would tell us whether to report this upstream to Hyprland
  or to Quickshell/Qt.
- Was `alpha=0.8` actually verified banding-free under HDR, or just assumed because it was
  never reported as a problem before this bug was noticed? Worth explicitly testing.
- If this does turn out to be a wlroots/driver blending precision bug, is there a Hyprland
  render setting (dithering, color management mode) that fixes it globally instead of
  papering over it per-surface in this repo?

**How to properly fix:** once the actual layer (Hyprland vs. Qt vs. driver) is identified,
either report/patch it upstream, or find a real Hyprland-side setting instead of forcing bar
opacity. Remove the `hdrActiveHere` workaround from `Bar.qml` once that's done.

## sichlink isn't deployed by install.sh

**Priority:** medium. **Complexity:** medium (packaging).

**Where:** `install.sh`, `packages.txt`, `quickshell/modules/Sichlink.qml`, `quickshell/scripts/phone-mirror.sh`.

The Phone tile/page's Phone Link parts (`Sichlink.qml`, `PhonePage.qml`) and `phone-mirror.sh`'s wireless fallback
need the `sichlink` daemon from the separate `~/Work/sichos/sichlink` repo. Today it's built and installed by
hand into `~/.local/bin` with a hand-installed `systemd --user` unit, and the phone app is sideloaded.
Without it everything degrades cleanly (the tile reads "Phone Link not installed", the mirror falls
back to plain adb), but a fresh install doesn't get it. Real fix: an RPM in the SichOS COPR (like the patched `cage`),
an `install.sh` step enabling the unit, then drop the `~/.local/bin` lookups.

## QD-OLED text: one strength for every screen, from a preloaded FreeType (workaround)

**Priority:** low. **Complexity:** high (the real fix is upstream; the shell-only one is medium).

**Where:** `oled-text/`, `quickshell/modules/OledText.qml`, `hypr/autostart.lua`,
`fontconfig/conf.d/56-sichos-oled.conf`, `quickshell/shell.qml` (`NativeTextRendering`).

**Symptom:** RGB-stripe subpixel text has coloured fringes on a QD-OLED (its subpixels form a triangle),
and grayscale is softer than the panel allows. Nothing in fontconfig, Qt or Wayland can describe that layout.

**Current workaround:** grayscale everywhere, plus, on machines where `oled-text/build.sh` was run, quickshell and
Firefox started through `launch`, which `LD_PRELOAD`s a private FreeType with the triangle geometry
(Settings > Displays > Text Rendering sets the strength).

**Why this isn't a real fix:**
- One geometry per process, so every screen gets it. The strength is a compromise: 100% looked best in
  Firefox on the Gigabyte MO27Q2A, 50% is set because of the laptop panel (whose layout was never checked).
- The geometry is a 27" MSI MPG 271QRX's, not measured on the Gigabyte.
- Only quickshell and Firefox. kitty draws grayscale only; Chrome/Electron/Flatpak apps are expected to use
  their own FreeType (not tested).
- Firefox is wired by hand on this machine (`~/.local/bin/firefox-dev` and its `.desktop` files), not by the repo.
- The library is pinned to one FreeType version and gets no Fedora updates (security fixes included): bump `VER`
  and `B2` in `build.sh` and rebuild. A change needs an app restart, and a plain `quickshell` start skips it.

**How to properly fix:**
- Upstream: a per-output subpixel layout that Wayland can carry (its enum has no triangle) and that Qt, GTK and
  Firefox follow. Watch https://bugs.kde.org/show_bug.cgi?id=472340 and
  https://discuss.kde.org/t/per-monitor-subpixel-rendering-qd-oled-normal-lcd-any-plans/51503 (has Qt/FreeType
  prototype patches, Qt Widgets only). Then drop `oled-text/` and the Text Rendering page.
- Until then, per screen in the shell only: a fontconfig alias of Inter that stays grayscale (untested), used by
  windows on non-QD-OLED screens. `Theme.uiFontFamily` is a singleton with no idea of the screen, so the ~470
  `Text` items need a per-window font; the bar alone would be a smaller first step.
- Cheap first check: whether the laptop panel fringes at 100% at all. If not, one strength is fine.
