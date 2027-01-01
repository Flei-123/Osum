#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `lxdebstore`: a glibc desktop app is installed through the real store path (which pulls the runtime),
# started through lxapp, stopped and removed again; the runtime must survive the removal.
#
# LXDEB_APPS="a b"   apps of ../../deb-apps.tsv to walk through (default: gridcraft)
# LXDEB_KEEP=<dir>   keep serial log, screenshots and server log there
set -uo pipefail
cd "$(dirname "$0")/../../../.."
APPS=${LXDEB_APPS:-gridcraft}
# 512-byte blocks: every package is stored twice during installation (archive and tree).
BLOCKS=${BLOCKS:-6000000}
INODES=${INODES:-90000}
GATE=LXDEBSTORE
T=$(mktemp -d)
. tools/linuxapps/lxstore/gate/lib.sh
trap gate_cleanup EXIT
need_tools qemu-system-x86_64 musl-gcc socat dpkg-deb python3

echo "== 1. build =="
gate_build

echo "== 2. signed package source =="
python3 -I tools/foreignapps/runtime/mkruntime.py build --out "$T/feed" \
    > "$T/runtime.log" 2>&1 || die "runtime build" "$T/runtime.log"
python3 -I tools/linuxapps/lxstore/mkdebpkgs.py --out "$T/feed" \
    --apps "$(echo $APPS | tr ' ' ,)" > "$T/pkgs.log" 2>&1 || die "package build" "$T/pkgs.log"
gate_sign_feed
ok "runtime, app packages and signed feed"

echo "== 3. guest =="
sed "s/__APPS__/$APPS/" tools/linuxapps/lxstore/gate/guest.sh > "$T/s.sh"
gate_boot "$T/s.sh" "$APPS" ""

echo "== 4. verdict =="
grep -qa '^==FINISHED==' "$T/guest.clean" && ok "the guest finished" || bad "the guest did not finish"
for app in $APPS; do
    expect "INSTALL-$app" "START-$app" 'installed=yes install=done' "$app installed through the store"
    expect "START-$app" "SHOT-$app" 'state=running pid=[0-9]+' "$app keeps running after start"
    expect "START-$app" "SHOT-$app" 'proc [^ ]+ +uid=1000' "$app runs as the session user"
    expect "STOP-$app" "REMOVE-$app" 'state=stopped' "$app stops"
    part "REMOVE-$app" "KEPT-$app" | grep "^$app " > /dev/null && bad "$app is still listed by opk" || ok "$app left the package list"
    [ "$(part "REMOVE-$app" "KEPT-$app" | grep -c 'exists=no')" -ge 1 ] && ok "$app payload removed" || bad "$app payload still there"
    [ "$(part "KEPT-$app" "END-$app" | grep -c 'exists=yes')" = 2 ] && ok "the runtime survives removing $app" || bad "removing $app damaged the runtime"
done
[ "$fail" -eq 0 ] || grep -vE '^(elf: |osum: |execas: )' "$T/guest.clean" | tail -60 | sed 's/^/        /'
echo "LXDEBSTORE: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
