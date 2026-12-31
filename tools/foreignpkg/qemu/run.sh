#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate foreignpkgqemu: in a signed-in session the file manager double-clicks an AppImage and a .deb, the installer
# asks, the program appears in the start menu, runs as that person and is removed again.
#   FOREIGNPKG_OUT   keeps serial log and screenshots there
#   FOREIGNPKG_MUTANT=noroute  the handler entries are dropped; the gate must go red
set -uo pipefail
cd "$(dirname "$0")/../../.."
ROOT=$(pwd)
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
OUT=${FOREIGNPKG_OUT:-$T/out}; mkdir -p "$OUT"; rm -f "$OUT"/*.ppm "$OUT"/*.png "$OUT"/serial.txt
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

bash tools/foreignpkg/qemu/build.sh "$T/pkg" > "$OUT/build.log" 2>&1 || { bad "packages and runtime"; tail -5 "$OUT/build.log"; exit 1; }
HANDLERS=etc/handlers.conf
[ "${FOREIGNPKG_MUTANT:-}" = noroute ] && { grep -v foreigninst "$HANDLERS" > "$T/handlers.conf"; HANDLERS=$T/handlers.conf; }
mkdir "$T/km"
python3 -I tools/wayland/genkeys.py --keymaps "$T/km" > "$OUT/keys.log" 2>&1 || { bad "keymaps"; exit 1; }
{
    cat "$T/pkg/specs"
    echo "/etc/handlers.conf=$HANDLERS@644"
    echo "/usr/share/wayd/"
    echo "/usr/share/wayd/keymap-us.xkb=$T/km/keymap-us.xkb"
    echo "/usr/share/wayd/keymap-de.xkb=$T/km/keymap-de.xkb"
    echo "/users/tester/apps/@700:1000:1000"
    echo "/users/tester/Downloads/@700:1000:1000"
    echo "/users/tester/a1-demo.AppImage=$T/pkg/a1-demo.AppImage@644"
    echo "/users/tester/Downloads/a2-demo.deb=$T/pkg/a2-demo.deb@644"
} > "$T/specs"
export DESIGNBUILD="${DESIGNBUILD:-$T/build}"
AUDIT_SPECS="$T/specs" AUDIT_INODES=40000 AUDIT_DISK_BLOCKS=2000000 AUDIT_TIMEOUT=1200 AUDIT_PROC=1 AUDIT_HOME_OWNER=1 \
    \
    bash tools/design/audit.sh "$OUT" accel=kvm uitrace=yes halt=900 autologin=tester extra="anmeldung wmshell vfs" \
    progs="glogin desktop taskbar launcher explorer sh echo ls cat ps theme lxapp foreigninst wayd dialogd" \
    drehbuch="$ROOT/tools/foreignpkg/qemu/install.txt" > "$OUT/audit.log" 2>&1

S="$OUT/serial.txt"
[ -s "$S" ] || { bad "no serial log"; tail -8 "$OUT/audit.log"; exit 1; }
seen() { grep -aqF "$1" "$S" && ok "$2" || bad "$2: no '$1'"; }
seen "explorer: start /users/tester/a1-demo.AppImage" "double-click opens the AppImage"
seen "foreigninst: installed a1-demo" "the AppImage is installed"
seen "explorer: start /users/tester/Downloads/a2-demo.deb" "double-click opens the .deb"
seen "foreigninst: installed deb-demo" "the .deb is installed"
seen "launcher: start /users/tester/apps/a1-demo.osp/start" "the start menu launches it"
grep -aq "lx: started.*uid=1000" "$S" && ok "it runs as the session user" \
    || bad "not uid 1000: $(grep -a '^lx:' "$S" | head -3 | tr '\n' ' ')"
seen "foreigninst: removed deb-demo" "it is removed again from the menu"
echo "FOREIGNPKGQEMU: $pass passed, $fail failed"
[ "$fail" = 0 ]
