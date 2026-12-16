#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
export DESIGNBUILD="$TMPD/build"
: > "$TMPD/flag"
bash tools/design/eh6.sh "$TMPD/run" accel=kvm tafel=nein moreprogs=term "xfile=/etc/termdump=$TMPD/flag" drehbuch=tools/termr3/script.txt > "$TMPD/run.log" 2>&1
S="$TMPD/run/serial.txt"
for n in t0-single t1-two t2-switched t3-plus t4-closed t5-one-left t6-gone; do
    [ -s "$TMPD/run/$n.ppm" ] && ok "picture $n taken" || bad "picture $n missing: $(tail -2 "$TMPD/run.log" | tr '\n' ' ')"
done
python3 tools/termr3/check.py "$S" | sed 's/^/        /'
python3 tools/termr3/check.py "$S" > "$TMPD/check.txt" 2>&1 && ok "Ring-3 terminal shows the typed command and its output" \
    || bad "marker missing in the Ring-3 terminal cells"
for n in t0-single t1-two; do
    python3 tools/termr3/pixels.py "$TMPD/run/$n.ppm" > "$TMPD/px-$n.txt" 2>&1 \
        && ok "picture $n: terminal window drawn, nothing outside it ($(cat "$TMPD/px-$n.txt"))" \
        || bad "picture $n: terminal pixel coverage wrong ($(cat "$TMPD/px-$n.txt"))"
done
python3 tools/termr3/pixels.py "$TMPD/run/t6-gone.ppm" > /dev/null 2>&1 \
    && bad "counter-proof: closed terminal still has window pixels" \
    || ok "counter-proof: closed terminal leaves no window pixels"
mkdir -p docs/shots/termr3
for n in t0-single t1-two t2-switched t3-plus t4-closed t5-one-left t6-gone; do
    [ -s "$TMPD/run/$n.ppm" ] && python3 tools/design/ppm2png.py "$TMPD/run/$n.ppm" "docs/shots/termr3/$n.png" > /dev/null 2>&1
done
echo
echo "TERMR3: $pass passed, $fail failed"
[ "$fail" = 0 ]
