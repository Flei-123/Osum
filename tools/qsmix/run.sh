#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/qsmix/run.sh -- the sound page of the quick settings panel lists one row per open mixer stream (name, peak meter, slider, mute) and drives the kernel mixer; with no stream there is no row.
#   heavy bash tools/qsmix/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
export DESIGNBUILD="$TMPD/build"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

BASE="desktop taskbar settings launcher explorer netview taskmgr edit sh echo ls cat ps uname date df mkdir rm cp mv grep head tail wc find du chmod id whoami touch true false sleep kill sort uniq rmdir theme locate dhcp"

cat > "$TMPD/with.txt" <<'DEOF'
warteauf 'launcher: ready' || 120
warte 6
taste meta_l
warte 5
tippe terminal
warte 3
taste ret
warte 12
warte 1
tippe mixhold
taste ret
warteauf 'mixhold: slots=' || 60
warte 4
taste meta_l-a
warteauf 'qs: open' || 30
warte 4
klickauf qssound
warteauf 'qs: mixmute' || 20
warte 2
foto 01-open
klickauf qsmixmute
warte 3
foto 02-muted
klickauf qsmixslider
warte 3
foto 03-slider
taste esc
warte 2
DEOF
cat > "$TMPD/without.txt" <<'DEOF'
warteauf 'launcher: ready' || 120
warte 6
taste meta_l-a
warteauf 'qs: open' || 30
warte 4
klickauf qssound
warteauf 'qs: pwback' || 20
warte 2
foto 01-open
taste esc
warte 2
DEOF

run_variant() {
    local name=$1 progs=$2
    local D="$TMPD/$name"
    for try in 1 2; do
        rm -rf "$D"
        bash tools/design/eh6.sh "$D" res=1280x800 accel=kvm ton=ja progs="$progs" drehbuch="$TMPD/$name.txt" > "$TMPD/$name.log" 2>&1
        grep -aq 'qs: open ' "$D/serial.txt" 2>/dev/null && break
    done
    if [ -n "${QSMIX_OUT:-}" ]; then
        mkdir -p "$QSMIX_OUT/$name"; cp "$D"/*.ppm "$D/serial.txt" "$TMPD/$name.log" "$QSMIX_OUT/$name/" 2>/dev/null
    fi
}

echo "== 1. two streams held by a program =="
run_variant with "$BASE mixhold"
S="$TMPD/with/serial.txt"
[ -s "$TMPD/with/03-slider.ppm" ] || { bad "no pictures: $(tail -n 3 "$TMPD/with.log" | tr '\n' ' ')"; echo "QSMIX: $pass passed, $fail failed"; exit 1; }
n=$(grep -aoE 'qs: mixslider x=' "$S" | wc -l)
[ "$n" -ge 2 ] && ok "the panel reports a slider row ($n reports)" || bad "no mixer slider reported"
grep -aqE 'qs: mixmute +x=[0-9]+ y=[0-9]+ w=[0-9]+ h=[0-9]+' "$S" && ok "the panel reports a mute button" || bad "no mute button reported"
grep -aqE 'qs: mix key=21[0-7] val=1' "$S" && ok "mute click reached the kernel mixer (slot muted)" || bad "mute click did not mute the slot"
grep -aqE 'qs: mix key=20[0-7] val=(4[0-9]|5[0-9]|6[0-9])' "$S" && ok "slider click set a middle volume in the kernel mixer" || bad "slider click did not change the slot volume"
grep -aqE 'panic|EXCEPTION' "$S" && bad "a panic or exception" || ok "no panic, no exception"
echo "== 2. counter-proof: no stream, no rows =="
run_variant without "$BASE"
S2="$TMPD/without/serial.txt"
[ -s "$TMPD/without/01-open.ppm" ] || bad "counter-proof run has no pictures"
grep -aq 'qs: pwback' "$S2" && ok "the sound page opened" || bad "the sound page did not open"
grep -aqE 'qs: mixslider +x=' "$S2" && bad "mixer rows appeared without a stream" || ok "without a stream no mixer row appears"
echo; echo "QSMIX: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
