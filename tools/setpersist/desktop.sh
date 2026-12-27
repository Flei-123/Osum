#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/setpersist/desktop.sh -- the user's display.scale beats the EDID size at boot.
#
#   bash tools/setpersist/desktop.sh
#
# A 1920x1080 panel of 293x165 mm makes the kernel pick 150 % (taskbar 42 px,
# 28 pt * 1.5). With display.scale=200 in /etc/settings.db, settingsd must
# re-apply 200 % before the desktop is up (taskbar 56 px). Counter-probes:
# no database keeps 150 %, and a settingsd without restore_stored() does too.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin SETPERSISTDESKTOP
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
ACC=tcg; [ -w /dev/kvm ] && ACC=kvm
EDID=$(python3 -I tools/fracscale/edid.py 293 165)
PROGS="desktop taskbar settings launcher theme explorer sh echo ls cat orientbus settingsd act"
printf 'display.scale=200\n' > "$TMPD/settings.db"

boot() { # <name> <tree> [with-db]
    local -a X=(xfile=/etc/settings.schema=etc/settings.schema)
    [ -n "${3:-}" ] && X+=("xfile=/etc/settings.db=$TMPD/settings.db")
    ( cd "$2" && FIRNLIB="$2/lib" bash tools/alltag/build.sh "$TMPD/$1" progs="$PROGS" "${X[@]}" \
        accel=$ACC uitrace=yes res=1920x1080 extra="edid=$EDID" ) > "$TMPD/$1.log" 2>&1
    [ -s "$TMPD/$1/serial.txt" ] || { bad "$1: no serial output"; tail -3 "$TMPD/$1.log"; return 1; }
}
bar_height() { grep -a 'taskbar: geom ' "$TMPD/$1/serial.txt" | tail -1 | sed -n 's/.* thick=\([0-9]*\) .*/\1/p'; }

echo "== 1. stored scale beats the EDID default =="
boot with "$(pwd)" db && {
    grep -aq 'fb: skala x1 .* pct=150' "$TMPD/with/serial.txt" && ok "the kernel picked 150 % from the EDID" || bad "no 150 % from the EDID"
    grep -aq 'settingsd: restore display.scale' "$TMPD/with/serial.txt" && ok "settingsd restored display.scale" || bad "settingsd did not restore display.scale"
    h=$(bar_height with); [ "$h" = 56 ] && ok "the taskbar is 56 px (200 %)" || bad "taskbar height $h, wanted 56"
}
echo "== 2. no stored value: the EDID default stays =="
boot without "$(pwd)" && { h=$(bar_height without); [ "$h" = 42 ] && ok "the taskbar is 42 px (150 %)" || bad "taskbar height $h, wanted 42"; }
echo "== 3. counter-probe: settingsd without restore =="
M="$TMPD/mut"; mkdir -p "$M"
tar -C "$(pwd)" --exclude=.git -cf - . | tar -C "$M" -xf -
sed -i 's/^    restore_stored()$//; s/^                restore_stored()$//' "$M/kernel/user/settingsd.fi"
if cmp -s "$M/kernel/user/settingsd.fi" kernel/user/settingsd.fi; then bad "mutant changed nothing"; else
    boot mutant "$M" db && { h=$(bar_height mutant); [ "$h" = 42 ] && ok "the mutant stays at 150 % (taskbar 42 px): the gate goes red on the old behaviour" || bad "mutant taskbar height $h, wanted 42"; }
fi
rm -rf "$M"
summary_emit "$pass" "$fail" 5
