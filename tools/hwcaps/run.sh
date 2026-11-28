#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/hwcaps/run.sh -- hardware presence: no battery row, no tray battery, no brightness slider unless the machine has them.
#   cases: none (plain QEMU), full (valid ACPI battery + backlight), invalid (VirtualBox-like battery: present, status unknown), light (backlight only)
#   bash tools/hwcaps/run.sh        HWCAPS_NOCP=1 skips the counter-proof on the old tree (HWCAPS_OLD=<ref>, default f5644b70f = main before this change)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
ROOT=$(pwd)
D=$(mktemp -d)
OLDWT=""
trap 'cd "$ROOT"; [ -n "$OLDWT" ] && git worktree remove --force "$OLDWT" >/dev/null 2>&1; rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
command -v iasl >/dev/null 2>&1 || { echo "  SKIP  iasl missing"; exit 0; }

mkdir -p "$D/asl"
sed 's/@FULL@/5000/g; s/@STATE@/1/; s/@RATE@/0x200/; s/@REM@/2500/; s/@VOLT@/0x2A30/' tools/battery/asl/plain.asl > "$D/asl/good.asl"
sed 's/@FULL@/0xFFFFFFFF/g; s/@STATE@/0/; s/@RATE@/0xFFFFFFFF/; s/@REM@/0xFFFFFFFF/; s/@VOLT@/0xFFFFFFFF/' tools/battery/asl/plain.asl > "$D/asl/unknown.asl"
( cd "$D/asl" && iasl good.asl >/dev/null 2>&1 && iasl unknown.asl >/dev/null 2>&1 ) || { echo "  FAIL  the AML tables do not compile"; exit 1; }
( cd tools/acpibl/asl && [ -f backlight.aml ] || iasl backlight.asl >/dev/null 2>&1 )
BL="-acpitable file=$ROOT/tools/acpibl/asl/backlight.aml"
GOOD="-acpitable file=$D/asl/good.aml"
UNK="-acpitable file=$D/asl/unknown.aml"

run_case() {
    local tree=$1 name=$2 extra=$3 build=$4
    ( cd "$tree" && DESIGNBUILD="$build" EH_APPEND="acpiev" EH_QEMU_EXTRA="$extra" /root/jarvis/bin/heavy bash tools/design/eh6.sh "$D/$name" \
        res=1280x800 uiscale=1 mode=dark accel=kvm tafel=nein drehbuch="$ROOT/tools/hwcaps/script.txt" > "$D/$name.log" 2>&1 )
}

caps_of() { grep -aoE 'qs: caps [0-9]+' "$D/$1/serial.txt" | head -1 | grep -oE '[0-9]+$'; }
height_of() { grep -aoE 'qs: open x=[0-9]+ y=[0-9]+ w=[0-9]+ h=[0-9]+' "$D/$1/serial.txt" | head -1 | sed -E 's/.* h=([0-9]+).*/\1/'; }
has_slider() { grep -aq 'qs: slider light' "$D/$1/serial.txt"; }
tray_bat() { grep -aoE 'taskbar: battery [01]' "$D/$1/serial.txt" | head -1 | grep -oE '[01]$'; }
opened() { grep -aq 'qs: open ' "$D/$1/serial.txt"; }

echo "== warm build + four cases"
run_case "$ROOT" none "" "$D/build"
for c in "full:$BL $GOOD" "invalid:$UNK" "light:$BL"; do
    n=${c%%:*}; x=${c#*:}
    run_case "$ROOT" "$n" "$x" "$D/build" &
done
wait
for n in none full invalid light; do
    opened $n && ok "$n: the quick panel opened" || bad "$n: the quick panel did not open ($(tail -n 2 "$D/$n.log" | tr '\n' ' '))"
done

echo "== none: nothing to show"
c=$(caps_of none)
[ -n "$c" ] && [ $((c & 3)) -eq 0 ] && ok "none: caps $c has no battery and no backlight bit" || bad "none: caps '${c:-missing}'"
has_slider none && bad "none: a brightness slider is built without a backlight" || ok "none: no brightness slider"
[ "$(tray_bat none)" = 0 ] && ok "none: no tray battery" || bad "none: tray battery state '$(tray_bat none)'"

echo "== full: both appear"
c=$(caps_of full)
[ -n "$c" ] && [ $((c & 3)) -eq 3 ] && ok "full: caps $c has battery and backlight" || bad "full: caps '${c:-missing}'"
has_slider full && ok "full: brightness slider built" || bad "full: no brightness slider"
[ "$(tray_bat full)" = 1 ] && ok "full: tray battery shown" || bad "full: tray battery state '$(tray_bat full)'"
hn=$(height_of none); hf=$(height_of full)
[ -n "$hn" ] && [ -n "$hf" ] && [ "$hf" -gt "$hn" ] && ok "full: the panel is taller than the empty one ($hf > $hn)" || bad "full: panel heights $hf vs $hn"

echo "== invalid battery (VirtualBox-like): present but unknown"
c=$(caps_of invalid)
[ -n "$c" ] && [ $((c & 1)) -eq 0 ] && ok "invalid: caps $c has no battery bit" || bad "invalid: caps '${c:-missing}'"
[ "$(tray_bat invalid)" = 0 ] && ok "invalid: no tray battery, no question mark" || bad "invalid: tray battery state '$(tray_bat invalid)'"
has_slider invalid && bad "invalid: slider without backlight" || ok "invalid: no brightness slider"

echo "== light only"
c=$(caps_of light)
[ -n "$c" ] && [ $((c & 3)) -eq 2 ] && ok "light: caps $c is backlight only" || bad "light: caps '${c:-missing}'"
has_slider light && ok "light: slider built" || bad "light: no slider"
[ "$(tray_bat light)" = 0 ] && ok "light: no tray battery" || bad "light: tray battery state '$(tray_bat light)'"

if [ -z "${HWCAPS_NOCP:-}" ]; then
    REF=${HWCAPS_OLD:-f5644b70f}
    echo "== counter-proof: $REF must fail the none and invalid checks"
    OLDWT="$D/oldwt"
    git worktree add --detach "$OLDWT" "$REF" >/dev/null 2>&1
    cp tools/design/eh6.sh "$OLDWT/tools/design/eh6.sh"
    ( cd "$OLDWT" && firnenv_prepare_old_tree . >/dev/null 2>&1 )
    run_case "$OLDWT" oldnone "" "$D/oldbuild" &
    run_case "$OLDWT" oldinvalid "$UNK" "$D/oldbuild2" &
    wait
    reds=0
    has_slider oldnone && reds=$((reds + 1))
    [ "$(tray_bat oldnone)" = 0 ] || reds=$((reds + 1))
    [ "$(tray_bat oldinvalid)" = 0 ] || reds=$((reds + 1))
    [ "$reds" -ge 2 ] && ok "counter-proof: the old tree goes red on $reds of 3 checks" || bad "counter-proof: the old tree failed only $reds of 3 checks"
fi

echo; echo "HWCAPS: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
