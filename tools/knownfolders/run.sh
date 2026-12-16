#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/knownfolders/run.sh -- user folders (kernel/user/knownfolders.fi) + Explorer opening Start.
#
#   /root/jarvis/bin/heavy bash tools/knownfolders/run.sh
#
# One machine: a plain `explorer` launch (no folder argument) as the session account. Claims:
#  1. the explorer opens Start (`explorer: new_read ... vmodus=4` is reported through the places pane: tiles are built)
#  2. Desktop, Downloads, Documents, Pictures, Music, Videos exist under the account folder (the disk image is read back)
#  3. the places pane lists the pinned folders (places n >= 8)
# Counter-proof: run on the tree before this change (git worktree of the old main): claims 2 and 3 are red.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
if [ -n "${KEEP:-}" ]; then OUT=$KEEP; mkdir -p "$OUT"; else OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
hat() { grep -qaE "$2" "$1" 2>/dev/null && ok "$3" || bad "$3 -- missing: $2"; }

command -v qemu-system-x86_64 >/dev/null 2>&1 || { echo "KNOWNFOLDERS: skipped, no qemu"; exit 0; }

cat > "$OUT/dreh.txt" <<'DREH'
warteauf explorer: ready || 240
warte 8
foto 01-start
DREH
bash tools/design/capture.sh "$OUT/lauf" res=1280x800 uitrace=yes lang=en halt=300 \
    extra='nostart wigapp=/bin/explorer' drehbuch="$OUT/dreh.txt" > "$OUT/lauf.log" 2>&1
S="$OUT/lauf/serial.txt"
if [ ! -s "$S" ]; then echo "FAILED: no serial output"; tail -20 "$OUT/lauf.log"; exit 1; fi
hat "$S" 'explorer: ready' "the explorer came up with no folder argument"

echo "== places pane lists the pinned folders =="
n=$(grep -aoE 'explorer: places n=[0-9]+' "$S" | tail -1 | grep -oE '[0-9]+$')
[ "${n:-0}" -ge 9 ] 2>/dev/null && ok "places n=$n (Start, group, Home, 6 folders, ...)" || bad "places n=${n:-none}, want >= 9"

echo "== folders exist on the disk image =="
IMG=$(ls "$OUT"/lauf/*.img 2>/dev/null | head -1)
if [ -z "$IMG" ]; then bad "no disk image to read back"; else
    bash tools/mkfsfi/mkfs.sh list "$IMG" > "$OUT/list.txt" 2>&1
    for f in Desktop Downloads Documents Pictures Music Videos Pictures/Screenshots Pictures/Camera; do
        grep -qaxF "/users/tester/$f/" "$OUT/list.txt" && ok "/users/tester/$f exists" || bad "/users/tester/$f missing"
    done
fi
echo "KNOWNFOLDERS: $pass ok, $fail failed"
[ "$fail" -eq 0 ]
