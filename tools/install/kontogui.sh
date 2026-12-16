#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/install/kontogui.sh -- THE INSTALLER'S ACCOUNT FIELDS, TYPED LIKE A HUMAN.
#
#   BAU=<dir with osum.mb + root.img> bash tools/install/kontogui.sh [outdir]
#
# tools/install/acceptance.sh gives the account through arguments (`account=`,
# `password=`); this runs the WINDOW the way a person does: clicks in the account
# fields, keys through the QEMU monitor, and reads what the installer says about
# its own state (`installer: account ks=<n> go=<0|1>`):
#
#   ks 0 empty name, 1 password too short, 2 password mismatch / repeat empty,
#   3 name + matching passwords ok, 4 valid name with empty password (allowed
#   with warning), 5 invalid name; go = whether the Install button is on.
#
#   1. a window with an empty form: the button is OFF (nothing was printed yet)
#   2. name `bob`            -> ks=4 go=1   (empty password allowed with warning)
#   3. password `abcd`       -> ks=2 go=0   (the repeat is still empty)
#   4. the repeat `abcd`     -> ks=3 go=1   (both passwords equal: button on)
#   5. one more key `x` in the repeat -> ks=2 go=0 again (the button goes off)
#   6. COUNTER-CHECK: a name starting with a digit (`1bob`) is invalid -> ks=5 go=0
set -uo pipefail
cd "$(dirname "$0")/../.."
export BOOT_KERNEL_COPY=1   # r1223: QEMU -kernel/-initrd has no boot medium; the installer needs /boot/osum.mb in the root
. tools/lib/qemu.sh
. tools/install/fields.sh
OUT=${1:-/tmp/kontogui}
mkdir -p "$OUT"
BAU=${BAU:-}
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
if [ -z "$BAU" ]; then
    BAU="$OUT/bau"
    bash tools/usbimg/build.sh "$BAU" > "$OUT/bau.log" 2>&1 || { echo "build failed"; tail -5 "$OUT/bau.log"; exit 1; }
fi
dd if=/dev/zero of="$OUT/blank.img" bs=1M count=0 seek=320 status=none
SER="$OUT/serial.txt"; SOCK="$OUT/mon.sock"; rm -f "$SER" "$SOCK"
APPEND="modfs osum vfs gfx wm wig wmhold wmdauer wighalt=900 nosched noproc nofs lang=de uiscale=1 wigapp=/bin/installer"
timeout 600 $QEMU_X86 -m 512 -kernel "$BAU/osum.mb" -initrd "$BAU/root.img" -append "$APPEND" \
    -serial "file:$SER" -display none -no-reboot \
    -device VGA,edid=on,xres=1280,yres=800,vgamem_mb=32 \
    -monitor "unix:$SOCK,server,nowait" \
    -drive "file=$OUT/blank.img,format=raw,if=ide,index=0" > "$OUT/qemu.log" 2>&1 &
QP=$!
trap 'kill $QP 2>/dev/null' EXIT
i=0
while [ $i -lt 600 ]; do
    grep -qa 'installer: ready' "$SER" 2>/dev/null && break
    kill -0 "$QP" 2>/dev/null || break
    sleep 0.5; i=$((i+1))
done
sleep 4
mon() { printf '%s\n' "$@" > "$OUT/m.txt"; python3 tools/wm/monitor.py "$SOCK" "$OUT/m.txt" > "$OUT/m.log" 2>&1; }
click() { python3 tools/themestore/click.py "$1" > "$OUT/c.txt"; python3 tools/wm/monitor.py "$SOCK" "$OUT/c.txt" > "$OUT/c.log" 2>&1; sleep 1; }
keys() { local k; for k in "$@"; do mon "sendkey $k"; sleep 0.35; done; sleep 1; }
last() { grep -a 'installer: account ks=' "$SER" | tail -1 | sed 's/.*account //'; }
grep -aq 'installer: ready' "$SER" && ok "the installer window is up" || { bad "no installer window"; tail -3 "$SER"; }
grep -aq 'installer: ready n=1' "$SER" && ok "one disk is listed (so the button CAN be on)" || bad "no disk listed"
[ -z "$(last)" ] && ok "empty form: nothing valid yet, the button is off" || bad "state before typing: '$(last)'"
F1=$(entry_centre $ENTRY_NAME); F2=$(entry_centre $ENTRY_PASSWORD); F3=$(entry_centre $ENTRY_REPEAT)
[ "$F1" != "0,0" ] && [ "$F2" != "0,0" ] && [ "$F3" != "0,0" ] && ok "the installer reports its account fields (name at $F1, password $F2, repeat $F3)" || bad "no field rectangles reported"
click "$F1"; keys b o b
[ "$(last)" = "ks=4 go=1" ] && ok "a valid name alone: empty password allowed with warning (ks=4, button on)" || bad "after the name: '$(last)'"
click "$F2"; keys a b c d
[ "$(last)" = "ks=2 go=0" ] && ok "name + password, the repeat empty: ks=2, button off" || bad "after the password: '$(last)'"
click "$F3"; keys a b c d
[ "$(last)" = "ks=3 go=1" ] && ok "both passwords equal: ks=3, the button is ON" || bad "after the repeat: '$(last)'"
keys x
[ "$(last)" = "ks=2 go=0" ] && ok "one more key in the repeat: the button goes OFF again" || bad "after a mismatch: '$(last)'"
# counter-check: a bad name (uppercase is lowered by the installer; a leading digit is rejected as ks=5)
click "$F1"; keys ctrl-a delete 1 b o b
l=$(last)
case "$l" in "ks=5 go=0") ok "a name starting with a digit is rejected (ks=5, button off)";; *) bad "bad name accepted: '$l'";; esac
kill $QP 2>/dev/null; wait $QP 2>/dev/null
echo
echo "KONTOGUI: $pass passed, $fail failed"
[ "$fail" = 0 ] || exit 1
exit 0
