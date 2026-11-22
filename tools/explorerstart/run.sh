#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
if [ -n "${KEEP:-}" ]; then OUT=$KEEP; mkdir -p "$OUT"; else OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
RES=${RES:-1280x800}
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
hat() { grep -qaE "$2" "$1" 2>/dev/null && ok "$3" || bad "$3 -- missing: $2"; }

command -v qemu-system-x86_64 >/dev/null 2>&1 || { echo "EXPLORERSTART: skipped, no qemu"; exit 0; }

cat > "$OUT/dreh.txt" <<'DREH'
warteauf explorer: ready || 240
warte 8
marke explorer: cd
doppelauf ftabzeile0
warteneu explorer: cd || 60
warte 3
marke explorer: start
klickauf frect70
warteneu explorer: start || 60
warte 4
foto 10-start
marke explorer: cd
klickauf frect302
warteneu explorer: cd || 60
warte 3
foto 11-opened
DREH
bash tools/design/capture.sh "$OUT/lauf" res="$RES" uitrace=yes lang=en halt=420 \
    extra='nostart wigapp=/bin/explorer,/users/justin' drehbuch="$OUT/dreh.txt" > "$OUT/lauf.log" 2>&1
S="$OUT/lauf/serial.txt"
if [ ! -s "$S" ]; then echo "FAILED: no serial output"; tail -20 "$OUT/lauf.log"; exit 1; fi
hat "$S" 'explorer: ready' "the explorer came up"
hat "$S" 'explorer: start ([4-9]|[1-9][0-9])$' "start page collected pinned and recent tiles"
hat "$S" 'explorer: crumbs n=1' "start page shows one crumb"
hat "$S" 'explorer: cd /users/justin/config' "a recent tile opens its folder"

python3 -I - "$S" <<'PY' && ok "tile grid: 3 columns, equal width, row pitch >= 60" || bad "tile grid geometry"
import re, sys
t = open(sys.argv[1], encoding="latin1").read()
rects = {}
for m in re.finditer(r"explorer: rect id=(\d+) kind=\d+ x=(\d+) y=(\d+) w=(\d+) h=(\d+)", t):
    rects[int(m.group(1))] = tuple(int(v) for v in m.groups()[1:])
tiles = [rects[k] for k in range(300, 324) if k in rects]
print("  tiles", tiles[:4])
ok = len(tiles) >= 4
if ok:
    ok = tiles[0][1] == tiles[1][1] == tiles[2][1] and tiles[0][0] < tiles[1][0] < tiles[2][0]
    ok = ok and tiles[0][2] == tiles[1][2] and tiles[0][3] >= 56
    ok = ok and tiles[3][1] >= tiles[0][1] + tiles[0][3]
sys.exit(0 if ok else 1)
PY

for k in explorer.start.quick explorer.start.favorites explorer.start.recent explorer.start.local explorer.start.fav_empty explorer.start.recent_empty explorer.count.items_only explorer.crumb.root explorer.search.start; do
    grep -qE "^$k =" locale/de/messages && grep -qE "^$k =" locale/en/messages \
        && ok "catalog key $k in de and en" || bad "catalog key $k missing"
done

echo "EXPLORERSTART: $pass passed, $fail failed"
[ "$fail" = 0 ]
