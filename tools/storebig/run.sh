#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `storebig` (r2198): a Firefox-sized package is installed through the real store path on four cores and an
# AHCI disk, while a second shell keeps polling. The install must finish and the system must never stop answering.
#
# BIG_MIB=420 BIG_FILES=3000 RAM_MIB=8192 CORES=4 BPS=0 (bytes/s disk throttle)  STOREBIG_KEEP=<dir>
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
. tools/lib/firnenv.sh
. tools/lib/pidkill.sh
export FIRNLIB="$(pwd)/lib"

BIG_MIB=${BIG_MIB:-420}
BIG_FILES=${BIG_FILES:-3000}
RAM_MIB=${RAM_MIB:-8192}
CORES=${CORES:-4}
BPS=${BPS:-0}
BLOCKS=${BLOCKS:-6000000}
PORT=${STOREBIG_PORT:-$(( 24000 + ($$ % 900) ))}
LIMIT=${STOREBIG_TIMEOUT:-2400}
# Longest pause between two polls that still counts as a responsive system.
MAX_GAP_S=${MAX_GAP_S:-15}
PROGS="sh ls cat echo sleep mkdir cp rm grep sync orientbus act stored opk ota xfx xfxstub tar"
OPK=$(python3 tools/lib/opkpfad.py)

pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
finish() { echo "STOREBIG: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit; }
die() { bad "$1"; tail -15 "$2" | sed 's/^/        /'; finish; }

for tool in qemu-system-x86_64 musl-gcc socat python3; do
    command -v "$tool" > /dev/null 2>&1 || { echo "STOREBIG: skipped, $tool is missing"; exit 0; }
done

T=$(mktemp -d)
SERVER=""
cleanup() {
    [ -z "$SERVER" ] || kill "$SERVER" 2> /dev/null
    [ -z "${STOREBIG_KEEP:-}" ] || cp "$T"/*.log "$T/guest.clean" "$STOREBIG_KEEP/" 2> /dev/null
    rm -rf "$T"
}
trap cleanup EXIT

echo "== 1. build =="
mkdir -p "$T/bin" "$T/src" "$T/pack" "$T/key"
cp -r kernel/user/. "$T/src/"
cp tools/xfx/xfxstub.fi "$T/src/"
USRC="$T/src" bash tools/sync/build.sh "$T/bin" 0 $PROGS > "$T/progs.log" 2>&1 || die "programs" "$T/progs.log"
"$FIRNC" -c --profile=app -o "$T/fetch.o" kernel/app/fetch.fi > "$T/fetch.log" 2>&1 \
    && ld -T kernel/user/user.ld -o "$T/bin/fetch.elf" "$T/fetch.o" >> "$T/fetch.log" 2>&1 || die "fetch" "$T/fetch.log"
strip --strip-all "$T/bin/fetch.elf"
musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none -o "$T/setsess" \
    tools/foreign/start.s tools/foreign/osum_main.c tools/actionbus/setsess.c > "$T/setsess.log" 2>&1 || die "setsess" "$T/setsess.log"
bash tools/build-kernel.sh "$T/k0.img" --stufe 0 > "$T/kernel.log" 2>&1 || die "kernel" "$T/kernel.log"
ok "kernel and programs"

echo "== 2. signed source, $BIG_MIB MiB in $BIG_FILES files =="
python3 -I tools/storebig/mkpayload.py "$T/pack/firefox.tar" "$T/bin/xfxstub.elf" "$BIG_MIB" "$BIG_FILES" \
    > "$T/payload.log" 2>&1 || die "payload" "$T/payload.log"
python3 "$OPK" schluessel "$T/key" > "$T/sign.log" 2>&1
python3 tools/xfx/mkstore.py --pack "$T/pack" --xfx-elf "$T/bin/xfx.elf" --user-js assets/xfx/user.js \
    --key "$T/key/geheim.key" --out "$T/feed" --version 1.0.0 > "$T/mk.log" 2>&1 || die "store source" "$T/mk.log"
rm -f "$T/pack/firefox.tar"
python3 tools/ota/mkcerts.py "$T/certs" ota.test 10.0.2.2 > "$T/certs.log" 2>&1 || die "certificates" "$T/certs.log"
python3 tools/ota/server.py --wurzel "$T/feed" --port "$PORT" --cert "$T/certs/srv.pem" --key "$T/certs/srv.key" \
    --log "$T/feed-server.log" > "$T/feed-server.out" 2>&1 &
SERVER="$!"
ok "signed feed"

echo "== 3. guest =="
printf 'root:x:0:0:root:/:/bin/sh\ntester:x:1000:1000:Tester:/users/tester:/bin/sh\n' > "$T/passwd"
printf 'root:x:0:\ntester:x:1000:\n' > "$T/group"
printf 'installieren=admin\nentfernen=admin\nadmins=1000\nautoapps=nein\n' > "$T/store.conf"
printf 'dryfirst jarvis\n' > "$T/policy"
printf 'quelle=https://10.0.2.2:%s\nname=ota.test\nabstand=3600\nauto=nein\nfrist=15\n' "$PORT" > "$T/ota.conf"
SPEC=(/lib/ /lib/mono.ttf=assets/osum-mono.ttf /lib/sans.ttf=assets/osum-sans.ttf
    /bin/ /t/ /tmp/@1777 /proc/ /dev/ /system/ /etc/ /etc/actions.d/ /etc/orientbus/ /etc/ssl/ /store/ /apps/
    /users/ /users/tester/@700:1000:1000 /var/ /var/log/ /run/ /usr/ /usr/share/ /usr/share/xfx/)
for p in $PROGS fetch; do SPEC+=("/bin/$p=$T/bin/$p.elf"); done
SPEC+=("/bin/setsess=$T/setsess" "/etc/passwd=$T/passwd" "/etc/group=$T/group"
    /etc/actions.d/store.actions=etc/actions.d/store.actions "/etc/orientbus/policy=$T/policy"
    "/etc/store.conf=$T/store.conf" "/etc/ota.conf=$T/ota.conf" "/etc/ssl/roots.pem=$T/certs/ca.pem"
    "/system/schluessel.pub=$T/key/oeffentlich.key" "/t/s.sh=tools/storebig/guest.sh")
bash tools/mkfsfi/mkfs.sh build "$T/disk.img" "$BLOCKS" --v3 --inodes=20000 --journal "${SPEC[@]}" \
    > "$T/mkfs.log" 2>&1 || die "disk image" "$T/mkfs.log"
ACCEL="-cpu ${OSUM_CPU:-Haswell}"
[ -r /dev/kvm ] && [ -w /dev/kvm ] && ACCEL="-accel kvm -cpu host"
DRIVE="file=$T/disk.img,format=raw,if=none,id=d0,cache=unsafe"
[ "$BPS" = 0 ] || DRIVE="$DRIVE,throttling.bps-total=$BPS"
started=$SECONDS
timeout "$LIMIT" qemu-system-x86_64 -machine q35 $ACCEL -smp "$CORES" -m "$RAM_MIB" -kernel "$T/k0.img" \
    -append "osum vfs nokbd bus gfx disp nic nip=10.0.2.15/24 ngw=10.0.2.2 nsvc=0 nwait=0 nosched noproc nofs noring3 smpfrueh script=sh /t/s.sh;exit" \
    -serial "file:$T/guest.log" -display none -no-reboot \
    -netdev user,id=n0 -device e1000,netdev=n0,mac=52:54:00:0a:0b:0c \
    -drive "$DRIVE" -device ahci,id=a0 -device ide-hd,drive=d0,bus=a0.0 \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$T/qemu.log" 2>&1
tr -cd '\11\12\15\40-\176' < "$T/guest.log" | tr -d '\r' > "$T/guest.clean"
echo "  guest ran $((SECONDS - started)) s"

echo "== 4. verdict =="
grep -qa '^==FINISHED==' "$T/guest.clean" && ok "the guest finished" || die "the guest did not finish" "$T/guest.clean"
grep -qa '^==INSTALLED==' "$T/guest.clean" && ok "the package is installed" || bad "the package is not installed"
python3 -I tools/storebig/gaps.py "$T/guest.clean" "$MAX_GAP_S" > "$T/gaps.log" 2>&1 \
    && ok "$(cat "$T/gaps.log")" || bad "$(cat "$T/gaps.log")"
grep -qaE 'hang: detected|KERNEL PANIC|user fault|soft lockup' "$T/guest.clean" \
    && bad "hang or fault lines in the log" || ok "no hang, panic or fault line"
finish
