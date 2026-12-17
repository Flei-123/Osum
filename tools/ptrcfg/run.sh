#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
#
# tools/ptrcfg/run.sh -- gate for L-001 (pointer speed, acceleration curve,
# natural scrolling, pointer size 1..4; kernel/drv/hid/ptrcfg.fi, kernel/gfx/cursor.fi).
#
# 1. build the kernel (stage 0)
# 2. boot it headless with the window manager word; the kernel prints one
#    `ptrcfg: case ...` line per curve case and one `ptrcfg: e2e ...` line
#    for a real packet through ps2m.usb_packet/apply
# 3. compare every line with the independent Python reference
#    (tools/ptrcfg/ref.py)
# 4. the settings schema carries mouse.speed / mouse.accel / mouse.natural
#    with `store /etc/mouse.conf`
# 5. counter-probe: the reference must differ between flat and accelerated
#    (a curve that is the identity everywhere would pass step 3 too)
#
# Usage: bash tools/ptrcfg/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  ok   %s\n' "$*"; }
bad() { fail=$((fail+1)); printf '  NEIN %s\n' "$*"; }

if ! command -v qemu-system-x86_64 >/dev/null 2>&1; then
    echo "PTRCFG: skipped, no qemu"; exit 0
fi

echo "== 1. reference =="
python3 tools/ptrcfg/ref.py > "$TMPD/ref.txt" || { bad "ref.py fails"; exit 1; }
n=$(wc -l < "$TMPD/ref.txt")
[ "$n" -ge 9 ] && ok "reference prints $n lines" || bad "reference prints only $n lines"
c0=$(grep -a 'case 0 ' "$TMPD/ref.txt" | sed 's/.*x=\([-0-9]*\) y=.*/\1/')
c3=$(grep -a 'case 3 ' "$TMPD/ref.txt" | sed 's/.*x=\([-0-9]*\) y=.*/\1/')
[ "$c0" != "$c3" ] && ok "counter-probe: accel on differs from flat ($c0 vs $c3)" \
    || bad "counter-probe: accel changes nothing"

echo "== 2. schema =="
for k in mouse.speed mouse.accel mouse.natural mouse.gestures pointer.size; do
    grep -q "^setting $k " etc/settings.schema && ok "$k in settings.schema" || bad "$k missing"
done
nk=0
for k in speed accel natural gestures pointersize; do
    grep -q "store /etc/mouse.conf $k\$" etc/settings.schema && nk=$((nk+1))
done
[ "$nk" = 5 ] \
    && ok "five keys stored in /etc/mouse.conf (speed accel natural gestures pointersize)" || bad "store lines wrong"

grep -A2 '^setting mouse.accel bool ' etc/settings.schema | grep -q 'default true' \
    && ok "mouse.accel is the Enhance pointer precision switch, default true (Windows default)" || bad "mouse.accel is not a bool defaulting to true"
grep -q '^settings.mouse.accel = Enhance pointer precision' locale/en/messages \
    && ok "English label: Enhance pointer precision" || bad "English label missing"

echo "== 2b. winaccel curve (host) =="
. tools/lib/firnenv.sh
python3 -I tools/ptrcfg/winaccel_ref.py --check > "$TMPD/check.txt" \
    && ok "reference: fixed point tracks the continuous model, gain rises with speed, crosses 1.0" \
    || { bad "reference properties"; head -5 "$TMPD/check.txt"; }
python3 -I tools/ptrcfg/winaccel_ref.py --table > "$TMPD/wa-ref.txt"
build_oracle() { # <lib dir> <out>
    FIRNLIB="$1" "$FIRNC" tools/ptrcfg/winaccel_oracle.fi -o "$2" 2> "$TMPD/oracle.err"
}
if build_oracle "$ROOT/lib" "$TMPD/oracle"; then
    "$TMPD/oracle" > "$TMPD/wa-got.txt"
    cmp -s "$TMPD/wa-got.txt" "$TMPD/wa-ref.txt" \
        && ok "lib/ptraccel/winaccel.fi equals the reference on all $(wc -l < "$TMPD/wa-ref.txt") table lines" \
        || bad "winaccel.fi differs from the reference ($(diff "$TMPD/wa-got.txt" "$TMPD/wa-ref.txt" | grep -c '^<') lines)"
else
    bad "winaccel oracle does not build"; head -5 "$TMPD/oracle.err"
fi
# negative controls: one wrong knee, one lost segment, one missing density term; the oracle must disagree with the reference
mutate_wa() { # name sed-expression
    local L="$TMPD/lib-$1"
    mkdir -p "$L/ptraccel"
    for d in lib/*; do [ "$(basename "$d")" = ptraccel ] || ln -s "$ROOT/$d" "$L/$(basename "$d")"; done
    sed -e "$2" lib/ptraccel/winaccel.fi > "$L/ptraccel/winaccel.fi"
    if cmp -s lib/ptraccel/winaccel.fi "$L/ptraccel/winaccel.fi"; then bad "control $1: the mutation changed nothing"; return; fi
    if ! build_oracle "$L" "$TMPD/o-$1"; then bad "control $1: mutated oracle does not build"; return; fi
    "$TMPD/o-$1" > "$TMPD/m-$1.txt"
    cmp -s "$TMPD/m-$1.txt" "$TMPD/wa-ref.txt" && bad "control $1: oracle stays green on a broken curve" || ok "control $1: oracle disagrees with the reference"
}
mutate_wa kneey    's/return 0x12FC00/return 0x13FC00/'
mutate_wa lastseg  's/while seg < KNEES - 2 \&\& /while seg < KNEES - 3 \&\& /'
mutate_wa noppi    's/\* ppi \* GAIN_ONE/* GAIN_ONE/'
mutate_wa rate     's/mag \* rate_hz \* FRAC_ONE/mag * FRAC_ONE/'

echo "== 3. kernel =="
KMB="${PTRCFG_KERNEL:-$TMPD/k.mb}"
if [ ! -s "$KMB" ]; then
    bash tools/build-kernel.sh "$KMB" --stufe 0 > "$TMPD/b.log" 2>&1 \
        && ok "kernel builds" || { bad "kernel build fails"; tail -8 "$TMPD/b.log"; exit 1; }
fi
bash tools/mkfsfi/mkfs.sh build "$TMPD/disk.img" 4096 /lib/ \
    /lib/mono.ttf=assets/osum-mono.ttf /lib/sans.ttf=assets/osum-sans.ttf \
    > "$TMPD/mkfs.txt" 2>&1 && ok "font disk built" || bad "mkfs.py fails"
timeout 120 $QEMU_X86 -kernel "$KMB" -m 256 \
    -append "gfx wm nokbd nosched noproc nofs fbres=800x600" \
    -serial "file:$TMPD/serial.txt" -display none -no-reboot \
    -vga std -global VGA.edid=off \
    -drive "file=$TMPD/disk.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
grep -a '^ptrcfg: ' "$TMPD/serial.txt" | sed 's/\r//' > "$TMPD/got.txt"
ng=$(wc -l < "$TMPD/got.txt")
[ "$ng" = "$n" ] && ok "kernel printed $ng ptrcfg lines" || bad "kernel printed $ng lines, expected $n"
i=0
while IFS= read -r want; do
    i=$((i+1))
    got=$(sed -n "${i}p" "$TMPD/got.txt")
    [ "$got" = "$want" ] && ok "$want" || bad "got '$got' expected '$want'"
done < "$TMPD/ref.txt"

echo "PTRCFG: $pass ok / $fail fail"
[ "$fail" = 0 ]
