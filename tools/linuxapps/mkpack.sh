#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/linuxapps/mkpack.sh <workdir from prep-firefox.sh> <outdir> -- builds the Firefox pack tar (<outdir>/pack/firefox.tar + manifest) with the libasound shim from lib/alsa forced in, and verifies it.
set -uo pipefail
cd "$(dirname "$0")/../.."
WD=${1:?workdir from prep-firefox.sh}
OUT=${2:?outdir}
. tools/lib/firnenv.sh
export FIRNLIB="$PWD/lib"
SHIM_DEST=usr/lib/libasound.so.2.0.0
mkdir -p "$OUT/pack" "$OUT/km"
$FIRNC --shared -o "$OUT/libasound.so.2.0.0" lib/alsa/libasound.fi > "$OUT/shim.log" 2>&1 || { cat "$OUT/shim.log"; exit 1; }
python3 -I tools/linuxapps/hpspec.py "$WD/fxrun/spec.txt" "$OUT/hp.spec" "$PWD/tools/linuxapps/fxrun.sh" > "$OUT/hpspec.log" 2>&1 || { cat "$OUT/hpspec.log"; exit 1; }
python3 tools/wayland/genkeys.py --keymaps "$OUT/km" > "$OUT/keys.log" 2>&1 || { tail -5 "$OUT/keys.log"; exit 1; }
python3 -I tools/linuxapps/hppack.py "$OUT/hp.spec" "$OUT/pack" --base-spec "$WD/fxrun/spec.txt" \
    --extra "/$SHIM_DEST=$OUT/libasound.so.2.0.0@755" \
    --extra "/usr/share/xfx/user.js=$PWD/assets/xfx/user.js@644" \
    --extra "/usr/share/xfx/userChrome.css=$PWD/assets/xfx/userChrome.css@644" \
    --extra "/usr/share/wayd/keymap-us.xkb=$OUT/km/keymap-us.xkb@644" --extra "/usr/share/wayd/keymap-de.xkb=$OUT/km/keymap-de.xkb@644" > "$OUT/pack.log" 2>&1 || { cat "$OUT/pack.log"; exit 1; }
cat "$OUT/pack.log"
tar -xOf "$OUT/pack/firefox.tar" "$SHIM_DEST" | cmp -s - "$OUT/libasound.so.2.0.0" || { echo "mkpack: pack holds a libasound that is not the shim"; exit 1; }
echo "mkpack: libasound shim is in the pack"
