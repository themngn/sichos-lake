#!/usr/bin/env bash
# QD-OLED subpixel text for quickshell and Firefox. Opt-in, per machine: only run this where the
# main screen is a QD-OLED (it puts colour fringes on an ordinary RGB-stripe LCD).
#
#   ./oled-text/build.sh            build and install; restart quickshell to use it
#   STRENGTH=75 ~/.local/lib/sichos-oled-text/launch firefox   one run at another strength
#   ./oled-text/build.sh remove     back to grayscale after a quickshell restart
#
# Builds a private FreeType in ~/.local/lib/sichos-oled-text (the system's is left alone)
# and a `launch` wrapper that hypr/autostart.lua starts quickshell through when it exists.
# Firefox (native, not Flatpak) works too, as `launch firefox` from a wrapper or its
# .desktop Exec; that part is set up by hand on each machine. Fedora's own FreeType can't
# do this: it's built in ClearType mode, which ignores the geometry. Needs gcc, cmake,
# ninja, pkg-config and the -devel packages of fontconfig and what FreeType links to.
set -euo pipefail

DEST="${DEST:-$HOME/.local/lib/sichos-oled-text}"
if [ "${1:-}" = remove ]; then
    rm -f "$DEST"/{libfreetype.so.6,oled-text.so,launch}
    rmdir "$DEST" 2>/dev/null || true
    echo "removed; restart quickshell"; exit 0
fi

VER=2.14.3
B2=26db1946b099abc73d9d249dc48303e70886e0b1cb7180d5b9538b3934dc677a1572a32573af6adabeeb1c1a2eef81f24399038d3d8e640c29bba77f6c8a3596
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
cd "$WORK"
curl -fsSL -m 120 -o ft.tar.xz "https://download-mirror.savannah.gnu.org/releases/freetype/freetype-$VER.tar.xz"
echo "$B2  ft.tar.xz" | b2sum -c --quiet
tar -xf ft.tar.xz

# The geometry comes from the environment (`launch` sets it), so a new strength needs a
# restart of the app, not a rebuild. Without it, FreeType's own RGB stripe.
f="freetype-$VER/src/smooth/ftsmooth.c"
sed -i '/^    sub\[2\]\.y = 0;$/r /dev/stdin' "$f" <<'C'

    {
      const char*  e = getenv( "SICHOS_LCD_GEOMETRY" );
      int          v[6], i;
      if ( e && sscanf( e, "%d,%d,%d,%d,%d,%d", v, v + 1, v + 2, v + 3, v + 4, v + 5 ) == 6 )
        for ( i = 0; i < 3; i++ ) { sub[i].x = v[2 * i]; sub[i].y = v[2 * i + 1]; }
    }
C
sed -i '1i #include <stdio.h>\n#include <stdlib.h>' "$f"
grep -q SICHOS_LCD_GEOMETRY "$f" || { echo "ftsmooth.c changed, patch not applied" >&2; exit 1; }

cmake -S "freetype-$VER" -B build -G Ninja -DBUILD_SHARED_LIBS=ON -DCMAKE_BUILD_TYPE=Release >/dev/null
ninja -C build >/dev/null
# shellcheck disable=SC2046
gcc -O2 -Wall -shared -fPIC "$HERE/oled-text.c" -o oled-text.so $(pkg-config --cflags --libs fontconfig)

cat > launch <<'L'
#!/bin/sh
# Written by oled-text/build.sh: runs "$@" with QD-OLED text. The strength (percent) is
# Settings > Displays > Text Rendering's, "shell" for quickshell and "firefox" for anything
# else; 0, or a missing file, runs it plain (grayscale).
d="$(dirname "$(readlink -f "$0")")"
case "${1##*/}" in quickshell) key=shell ;; *) key=firefox ;; esac
s="${STRENGTH:-$(sed -n "s/.*\"$key\": *\([0-9][0-9]*\).*/\1/p" "$HOME/.config/quickshell/oled-text.json" 2>/dev/null)}"
s="${s:-50}"
unset STRENGTH SICHOS_OLED_TEXT SICHOS_LCD_GEOMETRY
[ "$s" -gt 0 ] && [ -e "$d/libfreetype.so.6" ] && [ -e "$d/oled-text.so" ] || exec "$@"
# R, G, B subpixel centres (x y, 1/64 px, y up), measured on an MSI MPG 271QRX (27" QD-OLED,
# https://github.com/microsoft/PowerToys/issues/25595#issuecomment-3591905548), scaled
# towards the pixel's centre (= grayscale) by the strength.
v() { echo $(( ($1 * s + ($1 < 0 ? -50 : 50)) / 100 )); }
export SICHOS_LCD_GEOMETRY="$(v -16),$(v -17),0,$(v 16),$(v 16),$(v -17)"
export SICHOS_OLED_TEXT="$s"   # what the running shell compares the setting with
exec env LD_PRELOAD="$d/libfreetype.so.6:$d/oled-text.so" "$@"
L
mkdir -p "$DEST"
# install replaces the file rather than writing into one a running shell has mapped
install -m755 build/libfreetype.so.6 oled-text.so launch "$DEST/"
echo "installed in $DEST; restart quickshell"
