#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `winestore`: the Wine package is installed from a signed test feed, started through its own starter with an
# .exe and an .msi, and removed again.
#
# WINE_WD=<dir>      root prepared by ../../prep-wine.sh (built into the work directory when unset)
# LXDEB_KEEP=<dir>   keep serial log, screenshots and server log there
# WINE_EXE=<file>    also open this Windows program through the file handler and take a screenshot (evidence,
#                    not part of the verdict)
set -uo pipefail
cd "$(dirname "$0")/../../../.."
# 512-byte blocks: every package is stored twice during installation (archive and tree).
BLOCKS=${BLOCKS:-6000000}
INODES=${INODES:-90000}
LXDEB_TIMEOUT=${LXDEB_TIMEOUT:-4500}
GATE=WINESTORE
T=$(mktemp -d)
. tools/linuxapps/lxstore/gate/lib.sh
trap gate_cleanup EXIT
need_tools qemu-system-x86_64 musl-gcc socat bwrap python3 x86_64-w64-mingw32-gcc i686-w64-mingw32-gcc wixl

echo "== 1. build =="
gate_build
WD=${WINE_WD:-$T/wine}
if [ ! -f "$WD/run/spec.txt" ]; then
    bash tools/linuxapps/prep-wine.sh "$WD" > "$T/prep.log" 2>&1 || die "Wine root" "$T/prep.log"
fi

echo "== 2. signed package source =="
python3 -I tools/linuxapps/lxstore/mkpkgs.py --root "$WD/root" --out "$T/feed" --apps wine > "$T/pkgs.log" 2>&1 \
    || die "package build" "$T/pkgs.log"
gate_sign_feed
ok "Wine package and signed feed"

echo "== 3. guest =="
TESTS=$WD/root/usr/share/wine
# The guest test scripts need a BusyBox of their own; winerun uses the copy inside the Wine package.
# No window manager: with one, the store's confirmation is a dialog that `act confirm` cannot answer. Windows are
# covered by ../../wine-gate.sh and tools/wayland/fit.sh.
APP_SPEC=()
[ -z "${WINE_EXE:-}" ] || APP_SPEC=("/users/tester/app.exe=$WINE_EXE")
gate_boot tools/linuxapps/lxstore/gate/wine-guest.sh "${WINE_EXE:+app}" "" "${APP_SPEC[@]}" \
    /users/tester/hello.exe="$TESTS/hello.exe" /users/tester/hello.msi="$TESTS/hello.msi" \
    /t/wait.sh=tools/linuxapps/lxstore/gate/wine-wait.sh /bin/busybox="$WD/root/bin/busybox" \
    /etc/handlers.conf=etc/handlers.conf

echo "== 4. verdict =="
grep -qa '^==FINISHED==' "$T/guest.clean" && ok "the guest finished" || bad "the guest did not finish"
expect INSTALL EXE 'installed=yes install=done' "wine installed through the store"
expect EXE STOPPED 'hello-from-mingw' "the .exe given to the starter ran"
part STOPPED MSI | grep 'wineserver' | grep -v zombie > /dev/null && bad "stop left the Wine server running" || ok "stop ended the Wine server"
expect MSI RUN 'found=yes' "the .msi given to the starter installed its program"
expect RUN OPEN 'hello-from-mingw' "the installed program ran"
expect OPEN REMOVE 'hello-from-mingw' "opening an .exe starts it through the file handlers"
part REMOVE END | grep '^wine ' > /dev/null && bad "wine is still listed by opk" || ok "wine left the package list"
[ "$(part REMOVE END | grep -c 'exists=no')" = 3 ] && ok "wine payload removed" || bad "wine payload still there"
[ "$fail" -eq 0 ] || grep -vE '^(elf: |osum: |execas: |sys: )' "$T/guest.clean" | tail -60 | sed 's/^/        /'
echo "$GATE: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
