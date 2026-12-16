#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/../.."
WD=${1:?workdir from prep-firefox.sh}
OUT=${2:-$(mktemp -d)}
. tools/lib/tmpdir.sh
osum_tmp_guard "${2:-}" "$OUT"
bash tools/linuxapps/mkpack.sh "$WD" "$OUT" || exit 1
export SPEC="$OUT/pack/base.spec" GUI=1 GUI_EXTRA=tar DRIVE=ahci
export EXTRA="/firefox.tar=$OUT/pack/firefox.tar@644 /etc/fx3.sh=$PWD/tools/linuxapps/guest-fx3-window.sh@755"
export KARGS="gfx disp wm wmdauer wmshell osum vfs bus fremdtrace script=sh /etc/fx.sh;exit"
export BLOCKS=${BLOCKS:-2400000} TMO=${TMO:-2400} INODES=${INODES:-8192}
bash tools/linuxapps/run.sh "$WD" tools/linuxapps/guest-fx5-pack.sh "$OUT/run" > "$OUT/run.log" 2>&1
verdict=$(python3 -I tools/linuxapps/f5check.py "$OUT/run/ser.clean" 2>&1)
grep -a "FXPACK" "$OUT/run/ser.clean" | head -5
echo "PACK-GATE: $verdict"
[ "${verdict%% *}" = green ]
