#!/usr/bin/env bash
# usage: tools/storelive/run.sh <scenario> [polls]
# scenarios: list | certus | firefox
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="${FIRNLIB:-$ROOT/lib}"
. tools/lib/qemu.sh
SCEN=${1:-list}
POLLS=${2:-6}
SOURCE=${STORELIVE_SOURCE:-https://store.fleitec.com/osum/aktuell}
FEED_KEY=${STORELIVE_KEY:-/srv/store/osum/aktuell/schluessel.pub}
BLOCKS=${STORELIVE_BLOCKS:-300000}
WORK=${STORELIVE_WORK:-$(mktemp -d)}
[ -n "${STORELIVE_WORK:-}" ] || trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/bin"
export OSUM_CPU=${OSUM_CPU:-Haswell}
PROGS="sh ls cat echo sleep mkdir cp chmod rm orientbus act su stored opk ota apprights xfx tar"

. tools/lib/firnenv.sh
if [ ! -s "$WORK/bin/xfx.elf" ] || [ -n "${STORELIVE_REBUILD:-}" ]; then
    bash tools/sync/build.sh "$WORK/bin" 0 $PROGS > "$WORK/b.txt" 2>&1 || { tail -15 "$WORK/b.txt"; exit 1; }
    "$FIRNC" -c --profile=app -o "$WORK/fetch.o" kernel/app/fetch.fi > "$WORK/fe.txt" 2>&1 \
        && ld -T kernel/user/user.ld -o "$WORK/bin/fetch.elf" "$WORK/fetch.o" 2>>"$WORK/fe.txt" \
        && strip --strip-all "$WORK/bin/fetch.elf" || { tail -5 "$WORK/fe.txt"; exit 1; }
fi
if [ ! -s "$WORK/k0.img" ] || [ -n "${STORELIVE_REBUILD:-}" ]; then
    ./tools/build-kernel.sh "$WORK/k0.img" --stufe 0 > "$WORK/k.txt" 2>&1 || { tail -5 "$WORK/k.txt"; exit 1; }
fi
[ -s "$WORK/setsess" ] || musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none \
    -o "$WORK/setsess" tools/foreign/start.s tools/foreign/osum_main.c tools/actionbus/setsess.c || exit 1
python3 tools/hwnet/mkroots.py "$WORK/roots.pem" > "$WORK/roots.log" 2>&1 || { cat "$WORK/roots.log"; exit 1; }

printf 'root:x:0:0:root:/:/bin/sh\ntester:x:1000:1000:Tester:/:/bin/sh\n' > "$WORK/passwd"
printf 'root:x:0:\ntester:x:1000:\n' > "$WORK/group"
printf 'installieren=admin\nentfernen=admin\nadmins=1000\nautoapps=nein\n' > "$WORK/store.conf"
printf 'dryfirst jarvis\n' > "$WORK/policy"
printf 'nameserver 10.0.2.3\n' > "$WORK/resolv.conf"
printf 'source=%s\ninterval=3600\nauto=false\ntimeout=120\n' "$SOURCE" > "$WORK/ota.conf"

poll() { local n=$1 i; for i in $(seq 1 "$n"); do echo "sleep 30"; echo "act call store.status"; done; }
{
    echo "mkdir /users/tester"
    echo "orientbus serve 24000 &"
    echo "sleep -m 300"
    echo "stored serve 24000 &"
    echo "sleep 1"
    echo "setsess 1000"
    echo "echo ==NET=="
    echo "fetch -v -r /etc/ssl/roots.pem -o /tmp/INDEX.t ${SOURCE}/INDEX"
    echo "ls -l /tmp"
    echo "echo ==L0=="
    echo "act call store.refresh"
    poll 2
    echo "echo ==L1=="
    echo "act call store.list"
    case "$SCEN" in
        certus|firefox)
            echo "echo ==B0=="
            echo "ls /apps"
            echo "echo ==I0=="
            echo "act call store.install name=$SCEN"
            echo "act confirm last"
            poll "$POLLS"
            echo "sleep 20"
            echo "echo ==I1=="
            echo "act call store.status"
            echo "act call store.list"
            echo "sleep 5"
            echo "act call store.list"
            echo "ls -l /apps/$SCEN.osp/"
            echo "cat /apps/$SCEN.osp/INFO"
            echo "opk list"
            ;;
    esac
    echo "echo ==FERTIG=="
} > "$WORK/s.sh"

ARGS=(build "$WORK/g.img" "$BLOCKS" --v3 --inodes=4096 --karten=64 /lib/
    "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf"
    /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /etc/actions.d/ /etc/orientbus/ /etc/ssl/ /store/ /apps/ /users/ /var/ /var/log/ /run/ /usr/ /usr/share/ /usr/share/xfx/ /home/@755:0:0 /home/tester/@700:1000:1000)
for p in $PROGS fetch; do ARGS+=("/bin/$p=$WORK/bin/$p.elf"); done
ARGS+=("/bin/setsess=$WORK/setsess" "/etc/passwd=$WORK/passwd" "/etc/group=$WORK/group"
    "/etc/actions.d/store.actions=etc/actions.d/store.actions" "/etc/orientbus/policy=$WORK/policy"
    "/etc/resolv.conf=$WORK/resolv.conf" "/etc/store.conf=$WORK/store.conf" "/etc/ota.conf=$WORK/ota.conf" "/etc/ssl/roots.pem=$WORK/roots.pem"
    "/system/schluessel.pub=$FEED_KEY" "/t/s.sh=$WORK/s.sh")
if [ -z "${STORELIVE_NOBASE:-}" ]; then
    ARGS+=(/apps/certus.osp/ "/apps/certus.osp/INFO=assets/apps/certus.osp/INFO" "/apps/certus.osp/start=$WORK/bin/echo.elf")
fi
bash tools/mkfsfi/mkfs.sh "${ARGS[@]}" > "$WORK/mkfs.txt" 2>&1 || { tail -3 "$WORK/mkfs.txt"; exit 1; }

timeout "${STORELIVE_TIMEOUT:-2400}" $QEMU_X86 -cpu "$OSUM_CPU" -smp 1 -kernel "$WORK/k0.img" -m 1024 \
    -append "osum vfs nokbd bus nic nip=10.0.2.15/24 ngw=10.0.2.2 nsvc=0 nwait=0 script=sh /t/s.sh;exit" \
    -serial "file:$WORK/g.txt" -display none -no-reboot \
    -netdev user,id=n0 -device e1000,netdev=n0,mac=52:54:00:0a:0b:0c \
    -drive "file=$WORK/g.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
tr -cd '\11\12\15\40-\176' < "$WORK/g.txt" > "${STORELIVE_OUT:-$WORK/g.klar}"
rm -f "$WORK/g.img"
grep -qa '==FERTIG==' "${STORELIVE_OUT:-$WORK/g.klar}" && echo "STORELIVE: finished" || echo "STORELIVE: guest did not finish"
echo "log: ${STORELIVE_OUT:-$WORK/g.klar}"
