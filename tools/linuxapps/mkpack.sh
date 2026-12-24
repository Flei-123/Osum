#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/linuxapps/mkpack.sh <workdir from prep-firefox.sh> <outdir> -- builds the Firefox pack tar (<outdir>/pack/firefox.tar + manifest) and checks that it carries every library of firefox-dlopen.txt.
set -uo pipefail
cd "$(dirname "$0")/../.."
WD=${1:?workdir from prep-firefox.sh}
OUT=${2:?outdir}
mkdir -p "$OUT/pack" "$OUT/km"
python3 -I tools/linuxapps/hpspec.py "$WD/fxrun/spec.txt" "$OUT/hp.spec" "$PWD/tools/linuxapps/fxrun.sh" > "$OUT/hpspec.log" 2>&1 || { cat "$OUT/hpspec.log"; exit 1; }
python3 tools/wayland/genkeys.py --keymaps "$OUT/km" > "$OUT/keys.log" 2>&1 || { tail -5 "$OUT/keys.log"; exit 1; }
python3 -I tools/linuxapps/hppack.py "$OUT/hp.spec" "$OUT/pack" --base-spec "$WD/fxrun/spec.txt" \
    --extra "/usr/share/xfx/user.js=$PWD/assets/xfx/user.js@644" \
    --extra "/usr/share/xfx/userChrome.css=$PWD/assets/xfx/userChrome.css@644" \
    --extra "/usr/share/wayd/keymap-us.xkb=$OUT/km/keymap-us.xkb@644" --extra "/usr/share/wayd/keymap-de.xkb=$OUT/km/keymap-de.xkb@644" > "$OUT/pack.log" 2>&1 || { cat "$OUT/pack.log"; exit 1; }
cat "$OUT/pack.log"
tar -tf "$OUT/pack/firefox.tar" | sed 's#^\(\./\)\?#/#' > "$OUT/pack.list"
while read -r lib; do
    grep -qxF "$lib" "$OUT/pack.list" || { echo "mkpack: the pack holds no $lib; rebuild the workdir with prep-firefox.sh"; exit 1; }
done < <(grep '^/' tools/linuxapps/firefox-dlopen.txt)
echo "mkpack: all dlopen'ed libraries are in the pack"
