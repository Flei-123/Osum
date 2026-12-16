#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate wifitile: Settings > Wi-Fi tile unfolds on a tap (password entry, "Connect automatically", Connect), at 150 %,
# light and dark. Photos stay in the out dir for review; the judge OCRs the unfolded body.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
OUT=${1:-}
if [ -z "$OUT" ]; then OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
mkdir -p "$OUT"
export DESIGNBUILD="${DESIGNBUILD:-$OUT/build}"
export OSUM_TESTBED=on
export AUDIT_TIMEOUT="${AUDIT_TIMEOUT:-1700}"
SCALE_150=15
RES=1920x1080
HALT_SECONDS=300
DISK_BLOCKS=114688
PAGE_WAIT=120
# Centre of the first network tile (secured "OrientFake" of the fake adapter) at 150 % in the 1920x1080 window.
FIRST_TILE_X=640
FIRST_TILE_Y=220
FIRMWARE_PATH=/lib/firmware/intel/iwlwifi/iwlwifi-8265-36.ucode
ADAPTER_WORDS="iwlfhtest iwlfhbind nic wlanfirst wlanforce wfnoguard"
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  OK    $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; }

. tools/lib/firnenv.sh
mkdir -p "$OUT/blobs"
python3 -I tools/iwlfh/ref.py gen "$OUT/blobs" > "$OUT/blobs.log" 2>&1 || { bad "firmware reference blobs"; echo "WIFITILE: $pass passed, $fail failed"; exit 1; }

run_case() {
    local name=$1 mode=$2
    local dir="$OUT/$name"
    local dreh="$OUT/$name.txt"
    mkdir -p "$dir"
    {
        echo "warte 12"
        echo "klick 24,$((${RES#*x}-20))"; echo "warte 3"
        echo "klickauf start_Settings"; echo "warte 12"
        echo "warteauf settings: nav route=settings://personalization page=0 || 90"
        echo "taste ctrl-f"; echo "tippe wireless"; echo "warte 3"; echo "taste ret"
        echo "warteauf settings: nav route=settings://network/wifi || $PAGE_WAIT"; echo "warte 20"
        echo "foto folded"
        echo "klick $FIRST_TILE_X,$FIRST_TILE_Y"; echo "warte 4"
        echo "foto unfolded"
    } > "$dreh"
    DESIGNBUILD="$DESIGNBUILD" AUDIT_PROC=1 AUDIT_DISK_BLOCKS=$DISK_BLOCKS \
        AUDIT_MKFS_EXTRA="/lib/firmware/ /lib/firmware/intel/ /lib/firmware/intel/iwlwifi/ $FIRMWARE_PATH=$OUT/blobs/v7.bin" \
        bash tools/design/audit.sh "$dir" accel=kvm uitrace=yes fs=an "extra=$ADAPTER_WORDS" uiscale=$SCALE_150 mode=$mode \
        res="$RES" halt=$HALT_SECONDS drehbuch="$dreh" > "$OUT/$name.audit.log" 2>&1
}

# The first run builds the image into DESIGNBUILD; a parallel second build would clobber it.
run_case light light
run_case dark dark

judge() {
    local name=$1 label=$2 line
    local shot="$OUT/$name/unfolded.ppm"
    if [ ! -f "$shot" ]; then bad "$label: no screenshot"; return; fi
    if line=$(python3 -I tools/wifitile/check.py "$shot"); then ok "$label: $line"; else bad "$label: $line"; fi
}
judge light "150 %, light: unfolded tile shows password, auto-connect and Connect"
judge dark "150 %, dark: unfolded tile shows password, auto-connect and Connect"
for n in light dark; do
    c=$(grep -acE 'CRASH|EXCEPTION' "$OUT/$n/serial.txt" 2>/dev/null; true)
    [ "${c:-0}" = 0 ] || bad "$n: crash lines $c"
done
echo "WIFITILE: $pass passed, $fail failed"
[ "$fail" = 0 ]
