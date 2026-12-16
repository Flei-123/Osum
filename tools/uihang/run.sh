#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/uihang/run.sh -- gate "uihang": a desktop freeze with a running kernel must leave a hang report.
#
#   bash tools/uihang/run.sh
#
# stall.check sees a desktop loop without a round (with or without new input). After 1000 ticks (10 s) it calls hang.ui_stall, which writes a report
# (`hang: detected reason=ui`, `hang: report saved bytes N`) and copies it to the disk slot when one exists.
# Run A (`stallspin=1500`): the desktop loop busy-waits 15 s after the first input -> one `reason=ui` report.
# Run D (`stallspin=1500 stallspinat=1500`, no key at all): the loop stops for 15 s, 15 s after its first round, with no
# input -> one `reason=ui` report (polled touchpad/USB input cannot arrive while the loop is stuck, so this must not depend
# on new input), and the pointer rescue (kernel/ui/kgui/kgptr.fi) polls while the loop is stuck.
# Run B (clean) and run C (`stallspin=400`, 4 s): no `reason=ui`. B and C are the counter-proofs.
set -uo pipefail
cd "$(dirname "$0")/../.."
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
PROGS="desktop taskbar settings launcher explorer netview taskmgr edit sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq"
cat > "$TMPD/dreh.txt" <<EOT
warteauf 'taskbar: health' || 240
warte 4
taste esc
warte 3
taste esc
warte 25
foto 00-end
EOT
cat > "$TMPD/dreh-nokey.txt" <<EOT
warteauf 'taskbar: health' || 240
warte 40
foto 00-end
EOT
run_one() { # <name> <extra words> [script]
    mkdir -p "$TMPD/$1"
    ( DESIGNBUILD="$TMPD/$1/build" bash tools/design/eh6.sh "$TMPD/$1/o" res=1280x800 accel=kvm tafel=nein progs="$PROGS" \
        extra="$2" drehbuch="${3:-$TMPD/dreh.txt}" > "$TMPD/$1/o.log" 2>&1 )
}
. tools/lib/firnenv.sh
run_one a "stallspin=1500" &
run_one b "" &
run_one c "stallspin=400" &
run_one d "stallspin=1500 stallspinat=1500" "$TMPD/dreh-nokey.txt" &
wait
for r in a b c d; do
    [ -s "$TMPD/$r/o/serial.txt" ] || bad "run $r: no serial output: $(tail -n 3 "$TMPD/$r/o.log" | tr '\n' ' ')"
done
if [ "$fail" -gt 0 ]; then echo "UIHANG: $pass passed, $fail failed"; exit 1; fi
if [ -n "${UIHANG_OUT:-}" ]; then
    mkdir -p "$UIHANG_OUT"
    for r in a b c d; do cp "$TMPD/$r/o/serial.txt" "$UIHANG_OUT/serial-$r.txt" 2>/dev/null; done
fi
SA="$TMPD/a/o/serial.txt"; SD="$TMPD/d/o/serial.txt"; SB="$TMPD/b/o/serial.txt"; SC="$TMPD/c/o/serial.txt"
n=$(grep -ac '^hang: detected reason=ui' "$SA")
[ "$n" = 1 ] && ok "A 15 s desktop stall: exactly one reason=ui report" || bad "A: expected 1 reason=ui report, found $n"
grep -aq '^hang: report saved bytes' "$SA" && ok "A: report stored" || bad "A: no 'report saved' line"
grep -aiqE 'panic|kernel fault' "$SA" && bad "A: panic on the serial line" || ok "A: 0 panics"
[ -s "$TMPD/a/o/00-end.ppm" ] && ok "A: desktop drew a picture after the stall" || bad "A: no picture after the stall"
n=$(grep -ac '^hang: detected reason=ui' "$SD")
[ "$n" = 1 ] && ok "D 15 s loop stall without any input: exactly one reason=ui report" || bad "D: expected 1 reason=ui report, found $n"
grep -aqE '^kgptr: desktop loop back after [0-9]+ ticks, polls=[1-9]' "$SD" && ok "D: pointer rescue polled during the stall" || bad "D: no pointer rescue line"
grep -aq '^kgptr: ' "$SB" && bad "B clean: pointer rescue fired" || ok "B clean: no pointer rescue"
[ "$(grep -ac '^hang: detected reason=ui' "$SB")" = 0 ] && ok "B clean: no ui report" || bad "B clean: ui report"
grep -aq '^taskbar: health ' "$SB" && ok "B clean: desktop came up" || bad "B clean: no taskbar health"
[ "$(grep -ac '^hang: detected reason=ui' "$SC")" = 0 ] && ok "C 4 s stall: below the threshold, no ui report" || bad "C: ui report below the threshold"
echo; echo "UIHANG: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
