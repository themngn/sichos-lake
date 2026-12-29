# Repo path → deployed path

Split out of `CLAUDE.md` -- read that first (deploy/test workflow, UI style, the change checklists). Same rules as there: keep this in step with the code.

The authoritative mapping is `update.sh`'s `dest_for` / `sys_dest_for`; this is the prose version, with the why behind the odd ones. A new location needs a case there (see CLAUDE.md's checklists).

- Repo path → deployed path (implemented in `update.sh`'s `dest_for`/`sys_dest_for`) is a flat mapping unless noted otherwise: `hypr/` → `~/.config/hypr/` (top level only — files in a
  `hypr/` subdirectory are never deployed),
  `quickshell/` → `~/.config/quickshell/`, `kitty/kitty.conf` → `~/.config/kitty/kitty.conf`,
  `qt6ct/qt6ct.conf` → `~/.config/qt6ct/qt6ct.conf`, `hyprquickframe/theme.toml` →
  `~/.config/hyprquickframe/theme.toml`, `fastfetch/` → `~/.config/fastfetch/`, `fontconfig/` → `~/.config/fontconfig/`,
  `wallpaper/wallpaper.jpg` → `~/Pictures/wallpaper.jpg`, `nvim/init.lua` →
  `~/.config/nvim/init.lua`, `themes/pavucontrol-dark/gtk-4.0/gtk.css` →
  `~/.local/share/themes/pavucontrol-dark/gtk-4.0/gtk.css`, `desktop-overrides/*.desktop` →
  `~/.local/share/applications/*.desktop`, `applications/*.desktop` → `~/.local/share/applications/*.desktop` (SichOS's own
  entries, always deployed, unlike the per-app overrides), `applications/mimeapps.list` →
  `~/.local/share/applications/mimeapps.list` (archives → File Roller; that deprecated location ranks below
  `~/.config/mimeapps.list`, so the user's own picks still win), `autostart-overrides/nm-applet.desktop` →
  `~/.config/autostart/nm-applet.desktop`. `zsh/` is the one non-flat exception:
  `zsh/.zshrc` → `~/.zshrc`, `zsh/.zsh_plugins.txt` → `~/.zsh_plugins.txt`, `zsh/prompt.toml` →
  `~/.config/prompt.toml` (bare file, not under a subdirectory) — antidote has no dnf/COPR
  package and is installed manually (git clone) by the "==> zsh" `install.sh` step rather than
  via `packages.txt`. oh-my-posh is installed the same manual way (official installer script,
  pinned to `~/.local/bin`) even though Fedora does now package it — that package lags badly
  behind upstream (28.10.0 vs. 31.1.2 seen on this machine), so `install.sh` checks specifically
  for `~/.local/bin/oh-my-posh` rather than `command -v oh-my-posh`, which would match the stale
  system one first if it's ever installed (`~/.local/bin` does correctly precede `/usr/bin` in
  `PATH` once populated — confirmed on this machine);
  `~/.zsh_plugins.zsh` is antidote's own generated plugin bundle/cache, not tracked here. System-level
  targets (Plymouth theme, the polkit rule, SDDM) live outside `$HOME` entirely — see the
  matching `install.sh` step for their real destination: `plymouth/unlock/*` →
  `/usr/share/plymouth/themes/unlock/`, `polkit/49-sichos-timedate-locale.rules` →
  `/etc/polkit-1/rules.d/49-sichos-timedate-locale.rules`, `sddm/sichos/` →
  `/usr/share/sddm/themes/sichos/`, `sddm/10-theme.conf` → `/etc/sddm.conf.d/10-theme.conf`,
  `sddm/sysconfig-sddm` → `/etc/sysconfig/sddm` (XCURSOR_THEME/SIZE and WLR_NO_HARDWARE_CURSORS
  for cursor rendering). SDDM's Wayland greeter compositor is `cage` (`cage -s -d` in
  `10-theme.conf` — wlroots-based kiosk compositor with full native cursor support, replacing
  the upstream weston kiosk default which had no cursor rendering). `kernel-install.d/*.install` →
  `/etc/kernel/install.d/` (GRUB boot-menu branding — see its own header comment for why this
  retitles existing BLS entries in `/boot/loader/entries` instead of renaming `/etc/os-release`).
  `firewalld/localsend.xml` → `/etc/firewalld/services/localsend.xml` (only if firewalld is active).
  `udev/71-sichos-tablet.rules` → `/etc/udev/rules.d/` (uaccess on pen tablets' evdev nodes and `/dev/uinput`, for
  pen-buttons.py), `udev/70-sichos-hotspot.rules` → `/etc/udev/rules.d/` and `NetworkManager/90-sichos-hotspot.conf` →
  `/etc/NetworkManager/conf.d/` (the Wi-Fi page's Hotspot's second Wi-Fi interface, `sichos-ap0`, unmanaged by NM
  until `quickshell/scripts/hotspot.py` hands it over — see that script's header).

**QD-OLED text** (`oled-text/`, opt-in per machine, not installed by `install.sh`): `oled-text/build.sh` builds a
private FreeType with QD-OLED subpixel positions into `~/.local/lib/sichos-oled-text`, and `autostart.lua` starts
quickshell through its `launch` wrapper when that exists. Firefox can use the same wrapper from its `.desktop`
`Exec` (set up by hand per machine). `launch` reads the strengths from `oled-text.json` (Settings > Displays > Text Rendering). Everything else stays grayscale
(`fontconfig/conf.d/56-sichos-oled.conf`). A manual restart needs the wrapper too:
`quickshell kill; hyprctl eval 'hl.exec_cmd("$HOME/.local/lib/sichos-oled-text/launch quickshell")'`.
