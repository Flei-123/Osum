#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `lxdebstore`: a glibc desktop app is installed through the real store path (which pulls the runtime),
# started through lxapp, stopped and removed again; the runtime must survive the removal.
#
# LXDEB_APPS="a b"   apps of ../../deb-apps.tsv to walk through (default: gridcraft)
# LXDEB_KEEP=<dir>   keep serial log, screenshots and server log there
set -uo pipefail
cd "$(dirname "$0")/../../../.."
. tools/lib/qemu.sh
. tools/lib/firnenv.sh
. tools/lib/pidkill.sh
export FIRNLIB="$(pwd)/lib"

APPS=${LXDEB_APPS:-gridcraft}
# 512-byte blocks: every package is stored twice during installation (archive and tree).
BLOCKS=${BLOCKS:-6000000}
INODES=${INODES:-90000}
PORT=${LXDEB_PORT:-$(( 23000 + ($$ % 900) ))}
LIMIT=${LXDEB_TIMEOUT:-3000}
PROGS="sh ls cat echo sleep mkdir grep tail orientbus act stored opk ota xfx tar lxapp wayd"
OPK=$(python3 tools/lib/opkpfad.py)

pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
part() { awk -v a="==$1==" -v b="==$2==" '$0==a {f=1; next} $0==b {f=0} f' "$T/guest.clean"; }
expect() { part "$1" "$2" | grep -qE -- "$3" && ok "$4" || bad "$4 (no '$3' in $1)"; }
skip() { echo "LXDEBSTORE: skipped, $1"; exit 0; }
die() { bad "$1"; tail -15 "$2" | sed 's/^/        /'; echo "LXDEBSTORE: $pass passed, $fail failed"; exit 1; }

for tool in qemu-system-x86_64 musl-gcc socat dpkg-deb python3; do
    command -v "$tool" > /dev/null 2>&1 || skip "$tool is missing"
done

T=$(mktemp -d)
SERVER=""
cleanup() {
    [ -z "$SERVER" ] || kill "$SERVER" 2> /dev/null
    [ -z "${LXDEB_KEEP:-}" ] || cp "$T"/*.log "$T"/guest.clean "$T"/*.ppm "$LXDEB_KEEP/" 2> /dev/null
    rm -rf "$T"
}
trap cleanup EXIT

echo "== 1. build =="
mkdir -p "$T/bin" "$T/src" "$T/feed" "$T/key" "$T/km"
cp -r kernel/user/. "$T/src/"
cp tools/xfx/*.fi "$T/src/"
USRC="$T/src" bash tools/sync/build.sh "$T/bin" 0 $PROGS xfxt > "$T/progs.log" 2>&1 || die "programs" "$T/progs.log"
# `ota` downloads through /bin/fetch, which is not part of the user-program build.
"$FIRNC" -c --profile=app -o "$T/fetch.o" kernel/app/fetch.fi > "$T/fetch.log" 2>&1 \
    && ld -T kernel/user/user.ld -o "$T/bin/fetch.elf" "$T/fetch.o" >> "$T/fetch.log" 2>&1 || die "fetch" "$T/fetch.log"
strip --strip-all "$T/bin/fetch.elf"
musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none -o "$T/setsess" \
    tools/foreign/start.s tools/foreign/osum_main.c tools/actionbus/setsess.c > "$T/setsess.log" 2>&1 || die "setsess" "$T/setsess.log"
python3 tools/wayland/genkeys.py --keymaps "$T/km" > "$T/keys.log" 2>&1 || die "keymaps" "$T/keys.log"
bash tools/build-kernel.sh "$T/k0.img" --stufe 0 > "$T/kernel.log" 2>&1 || die "kernel" "$T/kernel.log"
ok "kernel and programs"

echo "== 2. signed package source =="
python3 -I tools/foreignapps/runtime/mkruntime.py build --out "$T/feed" --launcher "$T/bin/lxapp.elf" \
    > "$T/runtime.log" 2>&1 || die "runtime build" "$T/runtime.log"
python3 -I tools/linuxapps/lxstore/mkdebpkgs.py --out "$T/feed" --launcher "$T/bin/lxapp.elf" \
    --apps "$(echo $APPS | tr ' ' ,)" > "$T/pkgs.log" 2>&1 || die "package build" "$T/pkgs.log"
python3 "$OPK" schluessel "$T/key" > "$T/sign.log" 2>&1
python3 "$OPK" quelle "$T/feed" --schluessel "$T/key/geheim.key" >> "$T/sign.log" 2>&1 \
    && python3 tools/update/signpak.py "$T/key/geheim.key" "$T/feed"/*.opk >> "$T/sign.log" 2>&1 || die "signing" "$T/sign.log"
python3 tools/ota/mkcerts.py "$T/certs" ota.test 10.0.2.2 > "$T/certs.log" 2>&1 || die "certificates" "$T/certs.log"
ok "runtime, app packages and signed feed"

echo "== 3. guest =="
python3 tools/ota/server.py --wurzel "$T/feed" --port "$PORT" --cert "$T/certs/srv.pem" --key "$T/certs/srv.key" \
    --log "$T/feed-server.log" > "$T/feed-server.out" 2>&1 &
SERVER="$!"
printf 'root:x:0:0:root:/:/bin/sh\ntester:x:1000:1000:Tester:/users/tester:/bin/sh\n' > "$T/passwd"
printf 'root:x:0:\ntester:x:1000:\n' > "$T/group"
printf 'installieren=admin\nentfernen=admin\nadmins=1000\nautoapps=nein\n' > "$T/store.conf"
printf 'dryfirst jarvis\n' > "$T/policy"
printf 'source=https://10.0.2.2:%s\nname=ota.test\nabstand=3600\nauto=nein\nfrist=15\n' "$PORT" > "$T/ota.conf"
sed "s/__APPS__/$APPS/" tools/linuxapps/lxstore/gate/guest.sh > "$T/s.sh"
SPEC=(/lib/ /lib/mono.ttf=assets/osum-mono.ttf /lib/sans.ttf=assets/osum-sans.ttf
    /bin/ /t/ /tmp/@1777 /proc/ /dev/ /system/ /etc/ /etc/actions.d/ /etc/orientbus/ /etc/ssl/ /store/ /apps/
    /users/ /users/tester/@700:1000:1000 /var/ /var/log/ /run/ /usr/ /usr/bin/ /usr/share/ /usr/share/wayd/
    "/usr/share/wayd/keymap-us.xkb=$T/km/keymap-us.xkb" "/usr/share/wayd/keymap-de.xkb=$T/km/keymap-de.xkb")
for p in $PROGS xfxt fetch; do SPEC+=("/bin/$p=$T/bin/$p.elf"); done
SPEC+=("/bin/setsess=$T/setsess" "/etc/passwd=$T/passwd" "/etc/group=$T/group"
    /etc/actions.d/store.actions=etc/actions.d/store.actions "/etc/orientbus/policy=$T/policy"
    "/etc/store.conf=$T/store.conf" "/etc/ota.conf=$T/ota.conf" "/etc/ssl/roots.pem=$T/certs/ca.pem"
    "/system/schluessel.pub=$T/key/oeffentlich.key" "/t/s.sh=$T/s.sh")
bash tools/mkfsfi/mkfs.sh build "$T/disk.img" "$BLOCKS" --v3 "--inodes=$INODES" "${SPEC[@]}" > "$T/mkfs.log" 2>&1 \
    || die "disk image" "$T/mkfs.log"
ACCEL="-cpu ${OSUM_CPU:-Haswell}"
[ -r /dev/kvm ] && [ -w /dev/kvm ] && ACCEL="-accel kvm -cpu host"
started=$SECONDS
timeout "$LIMIT" qemu-system-x86_64 $ACCEL -smp 1 -kernel "$T/k0.img" -m 4096 \
    -append "osum vfs nokbd bus gfx disp nic nip=10.0.2.15/24 ngw=10.0.2.2 nsvc=0 nwait=0 keylog script=sh /t/s.sh;exit" \
    -serial "file:$T/guest.log" -display none -no-reboot -monitor "unix:$T/mon.sock,server,nowait" \
    -netdev user,id=n0 -device e1000,netdev=n0,mac=52:54:00:0a:0b:0c \
    -drive "file=$T/disk.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$T/qemu.log" 2>&1 &
QPID=$!
shot=""
while kill -0 "$QPID" 2> /dev/null; do
    grep -qa '^==FINISHED==' "$T/guest.log" 2> /dev/null && break
    for app in $APPS; do
        case " $shot " in *" $app "*) continue ;; esac
        grep -qa "^==SHOT-$app==" "$T/guest.log" 2> /dev/null || continue
        printf 'screendump %s\n' "$T/$app.ppm" | socat -t10 - "UNIX-CONNECT:$T/mon.sock" > /dev/null 2>&1
        shot="$shot $app"
    done
    sleep 2
done
osum_kill_tree "$QPID"
wait "$QPID" 2> /dev/null
tr -cd '\11\12\15\40-\176' < "$T/guest.log" | tr -d '\r' > "$T/guest.clean"
echo "  guest ran $((SECONDS - started)) s"

echo "== 4. verdict =="
grep -qa '^==FINISHED==' "$T/guest.clean" && ok "the guest finished" || bad "the guest did not finish"
for app in $APPS; do
    expect "INSTALL-$app" "START-$app" 'installed=yes install=done' "$app installed through the store"
    expect "START-$app" "SHOT-$app" 'state=running pid=[0-9]+' "$app keeps running after start"
    expect "START-$app" "SHOT-$app" 'proc [^ ]+ +uid=1000' "$app runs as the session user"
    expect "STOP-$app" "REMOVE-$app" 'state=stopped' "$app stops"
    part "REMOVE-$app" "KEPT-$app" | grep -q "^$app " && bad "$app is still listed by opk" || ok "$app left the package list"
    [ "$(part "REMOVE-$app" "KEPT-$app" | grep -c 'exists=no')" -ge 1 ] && ok "$app payload removed" || bad "$app payload still there"
    [ "$(part "KEPT-$app" "END-$app" | grep -c 'exists=yes')" = 2 ] && ok "the runtime survives removing $app" || bad "removing $app damaged the runtime"
done
[ "$fail" -eq 0 ] || grep -vE '^(elf: |osum: |execas: )' "$T/guest.clean" | tail -60 | sed 's/^/        /'
echo "LXDEBSTORE: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
