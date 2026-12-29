#!/usr/bin/env bash
# QD-OLED subpixel text for quickshell and Firefox. Opt-in, per machine: only run this where the
# main screen is a QD-OLED (it puts colour fringes on an ordinary RGB-stripe LCD).
#
#   ./oled-text/build.sh            build and install; restart quickshell to use it
#   STRENGTH=100 DEST=/tmp/x ./oled-text/build.sh   another strength, elsewhere, to compare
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

# R, G, B subpixel centres (x y, 1/64 px, y up), measured on an MSI MPG 271QRX (27" QD-OLED,
# https://github.com/microsoft/PowerToys/issues/25595#issuecomment-3591905548).
# STRENGTH (percent) scales them towards grayscale. 100 was picked by eye on a Gigabyte MO27Q2A
# in Firefox, over 75 and 50 (and, earlier, the 34" gen 1 values of AUR's freetype2-qdoled).
MEASURED=(-16 -17  0 16  16 -17)
STRENGTH="${STRENGTH:-100}"

VER=2.14.3
B2=26db1946b099abc73d9d249dc48303e70886e0b1cb7180d5b9538b3934dc677a1572a32573af6adabeeb1c1a2eef81f24399038d3d8e640c29bba77f6c8a3596
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
cd "$WORK"
curl -fsSL -m 120 -o ft.tar.xz "https://download-mirror.savannah.gnu.org/releases/freetype/freetype-$VER.tar.xz"
echo "$B2  ft.tar.xz" | b2sum -c --quiet
tar -xf ft.tar.xz

f="freetype-$VER/src/smooth/ftsmooth.c"
i=0
for m in "${MEASURED[@]}"; do
    v=$(( (m * STRENGTH + (m < 0 ? -50 : 50)) / 100 ))
    axis=x; [ $((i % 2)) -eq 1 ] && axis=y
    sed -i -E "s/^    sub\[$((i / 2))\]\.$axis = -?[0-9]+;/    sub[$((i / 2))].$axis = $v;/" "$f"
    grep -q "^    sub\[$((i / 2))\]\.$axis = $v;" "$f" || { echo "ftsmooth.c changed, geometry not set" >&2; exit 1; }
    i=$((i + 1))
done

cmake -S "freetype-$VER" -B build -G Ninja -DBUILD_SHARED_LIBS=ON -DCMAKE_BUILD_TYPE=Release >/dev/null
ninja -C build >/dev/null
# shellcheck disable=SC2046
gcc -O2 -Wall -shared -fPIC "$HERE/oled-text.c" -o oled-text.so $(pkg-config --cflags --libs fontconfig)

cat > launch <<'L'
#!/bin/sh
# Written by oled-text/build.sh. Runs "$@" with QD-OLED text, or plain if a file is missing.
d="$(dirname "$(readlink -f "$0")")"
[ -e "$d/libfreetype.so.6" ] && [ -e "$d/oled-text.so" ] || exec "$@"
exec env LD_PRELOAD="$d/libfreetype.so.6:$d/oled-text.so" "$@"
L
mkdir -p "$DEST"
# install replaces the file rather than writing into one a running shell has mapped
install -m755 build/libfreetype.so.6 oled-text.so launch "$DEST/"
echo "installed in $DEST; restart quickshell"
