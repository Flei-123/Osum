#!/usr/bin/env bash
set -uo pipefail
WD=${1:?workdir}
HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$WD/root/usr/share/wine"
OUT=$WD/root/usr/share/wine
x86_64-w64-mingw32-gcc -O1 -o "$OUT/hello.exe" "$HERE/wine-hello.c" || exit 1
i686-w64-mingw32-gcc -O1 -o "$OUT/hello32.exe" "$HERE/wine-hello.c" || exit 1
# No relocations: Windows has to load it at 0x400000, below the first address an OrientOS process may map.
i686-w64-mingw32-gcc -O1 -Wl,--image-base,0x400000,--disable-dynamicbase,--disable-reloc-section -o "$OUT/fixed32.exe" "$HERE/wine-hello.c" || exit 1
(cd "$OUT" && wixl -o hello.msi "$HERE/wine/hello.wxs") || exit 1
APP_PKGS=${APP_PKGS:-"wine $(grep -v '^#' "$HERE/store-extra/wine.apks" | tr '\n' ' ')"} APP_TREES="/usr/share/wine /opt/pfx" APP_HOOK="$HERE/mkprefix.sh" bash "$HERE/prep-apps.sh" "$WD"
