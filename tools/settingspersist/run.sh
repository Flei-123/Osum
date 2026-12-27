#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/settingspersist/run.sh -- Settings sliders on taskbar (page 20) and effects (page 21) persist to /etc/theme.conf
# even when the scheme page (24) was never opened.
#
#   /root/jarvis/bin/heavy bash tools/settingspersist/run.sh [<outdir>]
#
# Boot 1 (this tree) and boot 2 (counter-probe: parent of ff6049de0 + tools/settingspersist/rects.patch) run the same
# script: open page 20, drag the taskbar transparency slider, open page 21, drag the radius slider, close Settings,
# halt. tools/settingspersist/check.py compares /etc/theme.conf on the image with the seeded one.
set -uo pipefail
cd "$(dirname "$0")/../.."
export VM_STOP=guest   # the checks read the disk image afterwards (tools/lib/vmstop.sh)
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
OUT=${1:-}
if [ -z "$OUT" ]; then OUT=$(mktemp -d); fi
mkdir -p "$OUT"
OLD_TREE="$OUT/old-tree"
cleanup() {
    git worktree remove --force "$OLD_TREE" > /dev/null 2>&1
    [ -n "${PERSIST_KEEP_BUILD:-}" ] || rm -rf "$OUT/build" "$OUT/build-old"
    [ -n "${KEEP:-}" ] || [ -n "${1:-}" ] || true
}
trap cleanup EXIT
BASE_REF=${SETTINGSPERSIST_BASE:-ff6049de0^}
YRES=800
SEED_DARK=midnight
SEED_ACCENT=e0457b
SEED_TBA=100
SEED_WINA=100
TBA_DRAG=-150,0
RAD_DRAG=150,0
export AUDIT_TIMEOUT="${AUDIT_TIMEOUT:-1700}"
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  OK    $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; }

DREH="$OUT/drehbuch.txt"
{
  echo "warte 12"
  echo "klickauf start"; echo "warte 3"
  echo "klickauf start_Settings"; echo "warte 12"
  echo "warteauf settings: nav route=settings://personalization page=0 || 90"
  python3 -I tools/settingsnav/steps.py 20
  echo "warteauf settings: rect name=tbalph || 60"; echo "warte 2"
  # The hints under switches without hardware push the slider below the visible part of the page.
  echo "fahre 700,400"; echo "warte 1"; echo "rad -20"; echo "warte 3"
  echo "ziehnach srecttbalph $TBA_DRAG"; echo "warte 3"; echo "foto taskbar"
  python3 -I tools/settingsnav/steps.py 21
  echo "warteauf settings: rect name=efrad || 60"; echo "warte 2"
  echo "ziehnach srectefrad $RAD_DRAG"; echo "warte 3"; echo "foto effects"
  echo "taste alt-f4"; echo "warte 4"
} > "$DREH"

run_case() {
    local name=$1 tree=$2 builddir=$3
    mkdir -p "$OUT/$name"
    (cd "$tree" && DESIGNBUILD="$builddir" bash tools/design/audit.sh "$OUT/$name" accel=kvm uitrace=yes \
        mode=light dark_scheme=$SEED_DARK accent=$SEED_ACCENT taskbar_alpha=$SEED_TBA window_alpha=$SEED_WINA \
        halt=${PERSIST_HALT:-700} drehbuch="$DREH" > "$OUT/$name.audit.log" 2>&1)
}

git worktree add --detach "$OLD_TREE" "$BASE_REF" > "$OUT/old-tree.log" 2>&1 || { bad "base worktree $BASE_REF: $(tail -1 "$OUT/old-tree.log")"; echo "SETTINGSPERSIST: $pass passed, $fail failed"; exit 1; }
(cd "$OLD_TREE" && git apply "$ROOT/tools/settingspersist/rects.patch") || { bad "rects.patch does not apply to $BASE_REF"; echo "SETTINGSPERSIST: $pass passed, $fail failed"; exit 1; }
OLD_BUILD="${PERSIST_OLD_BUILD:-$OUT/build-old}"; mkdir -p "$OLD_BUILD"
DESIGNBUILD="${DESIGNBUILD:-$OUT/build}"
run_case new "$ROOT" "$DESIGNBUILD" &
run_case old "$OLD_TREE" "$OLD_BUILD" &
wait

judge() {
    local name=$1 expect=$2 label=$3 line status
    if [ ! -s "$OUT/$name/serial.txt" ]; then bad "$label: no serial log"; return; fi
    local img="$OUT/$name/disk.img"
    python3 -I tools/osum/mkfs.py cat "$img" /etc/theme.conf > "$OUT/$name.theme.conf" 2>/dev/null
    line=$(python3 -I tools/settingspersist/check.py "$OUT/$name/theme.conf" "$OUT/$name.theme.conf" "$SEED_TBA" "$SEED_WINA")
    status=$?
    if [ "$expect" = green ] && [ $status -eq 0 ]; then ok "$label: $line"
    elif [ "$expect" = red ] && [ $status -ne 0 ]; then ok "$label: $line"
    else bad "$label: expected $expect ($line)"; fi
}
judge new green "taskbar_alpha and radius saved, shape/dark_scheme/accent kept"
judge old red "counter-probe (before ff6049de0): conf unchanged or fields lost"
for n in new old; do
    c=$(grep -acE 'CRASH|EXCEPTION' "$OUT/$n/serial.txt" 2>/dev/null; true)
    [ "${c:-0}" = 0 ] || bad "$n: crash lines $c"
done
echo "SETTINGSPERSIST: $pass passed, $fail failed"
[ "$fail" = 0 ]
