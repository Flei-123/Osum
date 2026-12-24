#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/qsbattery/run.sh -- r2089: the OPEN quick settings follow the battery like the taskbar does. The ACPI table drains
# 5 % on every _BST read, so a panel that reads only while opening keeps the old number.
#   bash tools/qsbattery/run.sh      (QSBATTERY_OUT=<dir> keeps the pictures and the serial log)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin QSBATTERY
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"; summary_guard' EXIT
export DESIGNBUILD="$TMPD/build"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
finish() { summary_emit "$pass" "$fail"; exit; }
command -v iasl >/dev/null 2>&1 || { summary_note "skipped (iasl missing)"; exit 0; }

cp tools/qsbattery/drain.asl "$TMPD/"
( cd "$TMPD" && iasl drain.asl > iasl.log 2>&1 ) || { bad "drain.asl does not compile"; finish; }
export EH_QEMU_EXTRA="-acpitable file=$TMPD/drain.aml"
export EH_APPEND="${EH_APPEND:-} acpiev"
cat > "$TMPD/script.txt" <<'EOT'
warteauf 'taskbar: steht|taskbar: geom' || 150
warte 5
taste meta_l-a
warteauf 'qs: open' || 30
warte 3
foto 01-open
warte 32
foto 02-later
taste esc
warte 3
EOT
bash tools/design/eh6.sh "$TMPD/o" res=1280x800 accel=kvm tafel=nein mode=light drehbuch="$TMPD/script.txt" > "$TMPD/o.log" 2>&1
S="$TMPD/o/serial.txt"
[ -n "${QSBATTERY_OUT:-}" ] && { mkdir -p "$QSBATTERY_OUT"; cp "$TMPD/o/"*.ppm "$S" "$TMPD/o.log" "$QSBATTERY_OUT/" 2>/dev/null; }
[ -s "$TMPD/o/02-later.ppm" ] || { bad "pictures missing: $(tail -n 3 "$TMPD/o.log" | tr '\n' ' ')"; finish; }

seen=$(sed -n '/^qs: open/,$p' "$S" | grep -a '^qs: battery ' | awk '{print $3}' | tr '\n' ' ')
read -r -a levels <<<"$seen"
[ "${#levels[@]}" -ge 2 ] && ok "the open panel picked up new levels: $seen" || bad "the open panel saw fewer than 2 new levels: [$seen]"
[ "${#levels[@]}" -ge 2 ] && [ "${levels[1]}" -lt "${levels[0]}" ] && ok "the level follows the drain" || bad "the level does not fall: [$seen]"

line=$(grep -a '^qs: open' "$S" | head -1)
geo() { sed -n "s/.* $1=\([0-9]*\).*/\1/p" <<<"$line"; }
# the battery button sits in the footer row at the bottom of the panel
changed=$(python3 -I - "$TMPD/o/01-open.ppm" "$TMPD/o/02-later.ppm" "$(geo x)" "$(geo y)" "$(geo w)" "$(geo h)" <<'PY'
import sys
FOOTER = 64
def load(p):
    d = open(p, "rb").read(); f = []; at = 2
    while len(f) < 3:
        while d[at:at+1].isspace(): at += 1
        s = at
        while not d[at:at+1].isspace(): at += 1
        f.append(int(d[s:at]))
    return f[0], d[at+1:]
W, a = load(sys.argv[1]); _, b = load(sys.argv[2])
x, y, w, h = (int(v) for v in sys.argv[3:7])
n = 0
for r in range(y + h - FOOTER, y + h):
    for c in range(x, x + w // 2):
        o = 3 * (r * W + c)
        n += a[o:o+3] != b[o:o+3]
print(n)
PY
)
[ "${changed:-0}" -gt 20 ] && ok "the battery button was repainted ($changed pixels differ)" || bad "the battery button did not change on screen (${changed:-none} pixels)"
finish
