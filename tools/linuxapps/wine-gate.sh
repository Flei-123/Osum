#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/../.."
WD=${1:?workdir from prep-wine.sh}
OUT=${2:-$(mktemp -d)}
. tools/lib/tmpdir.sh
osum_tmp_guard "${2:-}" "$OUT"
EXPECT=${EXPECT:-tools/linuxapps/wine-expected-red.txt}
mkdir -p "$OUT"
if [ -z "${KERNEL:-}" ]; then
    ./tools/build-kernel.sh "$OUT/k0.img" --stufe 0 --base "${WIDE_KERNEL_BASE:-0x4000000}" > "$OUT/kernel.log" 2>&1 || { echo "  FAIL  wide kernel build"; tail -5 "$OUT/kernel.log"; exit 1; }
    export KERNEL=$OUT/k0.img
fi
DRIVE=${DRIVE:-ahci} KARGS=${KARGS:-osum vfs nokbd nosched noproc nofs} SPEC=${SPEC:-$WD/run/spec.txt} BLOCKS=${BLOCKS:-2400000} INODES=${INODES:-20000} TMO=${TMO:-2700} DONE=FX-END \
    bash tools/linuxapps/run.sh "$WD" tools/linuxapps/guest-wine.sh "$OUT/run" > "$OUT/run.log" 2>&1
pass=0
fail=0
while read -r name verdict _; do
    want=ok
    grep -qx "$name" "$EXPECT" && want=red
    if [ "$verdict" = "$want" ]; then pass=$((pass + 1)); printf '  OK    %s is %s\n' "$name" "$verdict"
    else fail=$((fail + 1)); printf '  FAIL  %s is %s, expected %s\n' "$name" "$verdict" "$want"; fi
done < <(grep -a '^WINE-RESULT ' "$OUT/run/ser.clean" | awk '{print $2, $3}')
total=$((pass + fail))
MIN_RESULTS=9
[ "$total" -ge "$MIN_RESULTS" ] || { fail=$((fail + 1)); echo "  FAIL  only $total results, guest script incomplete"; }
echo "LINUXAPPS-WINE-GATE: $pass matched, $fail differ"
[ "$fail" -eq 0 ]
