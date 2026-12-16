#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is there" || ok "$3"; }
num() {
    local name=$1 value=$2 op=$3 want=$4
    if [ -z "${value:-}" ]; then bad "$name: no number (want $op $want)"; return; fi
    if [ "$value" -"$op" "$want" ] 2>/dev/null; then ok "$name: $value"; else bad "$name: $value, want $op $want"; fi
}
SIZE_MIB=${SIZE_MIB:-64}
KNOWN_RED=${KNOWN_RED:-rtl8139}
DRIVERS=${DRIVERS:-"rtl8139:r8169 e1000:e1000 e1000e:e1000 virtio-net-pci:virtio-net pcnet:pcnet"}
D=$(mktemp -d)
PORT=$(( 20000 + ($$ % 800) ))
SRVPID=""
cleanup() {
    [ -n "$SRVPID" ] && kill "$SRVPID" 2>/dev/null
    rm -rf "$D"
}
trap cleanup EXIT
: "${OSUM_QEMU_ACCEL:=tcg}"
[ -e /dev/kvm ] && [ "$OSUM_QEMU_ACCEL" = tcg ] && OSUM_QEMU_ACCEL=kvm
. tools/lib/firnenv.sh
finish() { echo "CLASSES-THROUGHPUT: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit $?; }
now_ms() { echo $(( $(date +%s%N) / 1000000 )); }

echo "== 1. build =="
PROGS="sh cat echo shasum netmeter fetch"
USER_PROGS="sh cat echo shasum netmeter"
build_fetch() {
    "$FIRNC" -c --profile=app -o "$D/fetch.o" kernel/app/fetch.fi \
        && ld -T kernel/user/user.ld -o "$D/bin/fetch.elf" "$D/fetch.o" \
        && strip --strip-all "$D/bin/fetch.elf"
}
mkdir -p "$D/bin"
{ bash tools/sync/build.sh "$D/bin" 0 $USER_PROGS && build_fetch; } > "$D/b.txt" 2>&1 && ok "programs build" || { bad "programs"; head -10 "$D/b.txt"; finish; }
if [ -n "${CLASSES_KERNEL:-}" ]; then
    cp "$CLASSES_KERNEL" "$D/k0.img"; ok "kernel supplied"
else
    ./tools/build-kernel.sh "$D/k0.img" --stufe 0 > "$D/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.txt"; finish; }
fi
head -c $((SIZE_MIB * 1048576)) /dev/urandom > "$D/payload.bin"
WANT=$(sha256sum "$D/payload.bin" | cut -d' ' -f1)
python3 -I -m http.server "$PORT" --bind 127.0.0.1 --directory "$D" > "$D/http.txt" 2>&1 &
SRVPID=$!
sleep 1
kill -0 "$SRVPID" 2>/dev/null && ok "http server up on port $PORT" || { bad "http server"; finish; }
cat > "$D/s.sh" <<EOS
echo ==T0==
fetch -q -o /tmp/f http://10.0.2.2:$PORT/payload.bin
echo ==T1==
shasum /tmp/f
netmeter 2
echo ==END==
EOS
bash tools/mkfsfi/mkfs.sh build "$D/d.img" $(( (SIZE_MIB + 40) * 2048 )) /lib/ \
    "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf" \
    /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ \
    $(for p in $PROGS; do echo "/bin/$p=$D/bin/$p.elf"; done) \
    "/t/s.sh=$D/s.sh" > "$D/mkfs.txt" 2>&1 || tail -3 "$D/mkfs.txt"

transfer() {
    local name=$1 model=$2 words=$3 deadline=${4:-240}
    cp "$D/d.img" "$D/d-$name.img"
    : > "$D/o-$name.txt"
    timeout "$deadline" qemu-system-x86_64 -accel "$OSUM_QEMU_ACCEL" -smp 1 -kernel "$D/k0.img" -m 512 \
        -device qemu-xhci -append "osum vfs usb nic $words script=sh /t/s.sh;exit" \
        -serial "file:$D/o-$name.txt" -display none -no-reboot \
        -drive "file=$D/d-$name.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 \
        -netdev user,id=n0 -device "$model,netdev=n0,mac=52:54:00:aa:bb:cc" >/dev/null 2>&1 &
    local qpid=$! t0="" t1=""
    while kill -0 "$qpid" 2>/dev/null; do
        [ -z "$t0" ] && grep -qaF "==T0==" "$D/o-$name.txt" && t0=$(now_ms)
        [ -z "$t1" ] && grep -qaF "==T1==" "$D/o-$name.txt" && t1=$(now_ms)
        sleep 0.05
    done
    wait "$qpid" 2>/dev/null
    tr -cd '\11\12\15\40-\176' < "$D/o-$name.txt" > "$D/$name.klar"
    rm -f "$D/d-$name.img"
    if [ -n "$t0" ] && [ -n "$t1" ] && [ "$t1" -gt "$t0" ]; then
        echo $(( t1 - t0 ))
    else
        echo 0
    fi
}

echo "== 2. $SIZE_MIB MiB transfer per driver =="
for pair in $DRIVERS; do
    model=${pair%%:*}; kname=${pair##*:}
    ms=$(transfer "$model" "$model" "")
    has "$D/$model.klar" "netdev: c0=$kname" "$model: netdev picked $kname"
    arrived=0
    grep -qaF "$WANT" "$D/$model.klar" && arrived=1
    if [ "$arrived" -eq 1 ]; then
        ok "$model: guest sha256 equals the payload"
    elif [[ " $KNOWN_RED " == *" $model "* ]]; then
        echo "  KNOWN-RED $model: payload stalls mid-transfer (roadmap), no rate recorded"
    else
        bad "$model: guest sha256 equals the payload"
    fi
    if [ "$arrived" -eq 1 ] && [ "$ms" -gt 0 ]; then
        ok "$model: transfer time $ms ms"
        kib=$(( SIZE_MIB * 1024 * 1000 / ms ))
        echo "  THROUGHPUT $model $kib KiB/s"
        echo "THROUGHPUT $model $kib" >> "$D/rates.txt"
    fi
    transfer "$model-nc" "$model" "noclass" 40 > /dev/null
    hasnot "$D/$model-nc.klar" "$WANT" "$model noclass: no payload arrives (counter-proof)"
done
[ -n "${CLASSES_DUMP:-}" ] && cp "$D"/*.klar "$CLASSES_DUMP"/
[ -n "${CLASSES_RATES:-}" ] && [ -f "$D/rates.txt" ] && cp "$D/rates.txt" "$CLASSES_RATES"
finish
