#!/usr/bin/env bash
#
set -u

cd "$(dirname "$0")/../.." || exit 1
. tools/lib/qemu.sh

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT

pass=0
fail=0
ok() { echo "    ok  -- $1"; pass=$((pass + 1)); }
bad() { echo "    NOT -- $1"; fail=$((fail + 1)); }
zahl() { grep -aoE "$2" "$1" 2>/dev/null | tail -1 | grep -oE '[0-9]+' | tail -1; }

. tools/lib/firnenv.sh
if ! command -v qemu-system-x86_64 >/dev/null 2>&1; then
    echo "VSYNC: skipped, qemu-system-x86_64 is missing"
    exit 0
fi

echo "== 1. bauen =="
if bash tools/build-kernel.sh "$TMPD/k.mb" > "$TMPD/b.log" 2>&1; then
    ok "Kernel gebaut ($(stat -c%s "$TMPD/k.mb") Oktette)"
else
    bad "the kernel cannot be built"
    sed 's/^/        /' "$TMPD/b.log" | head -12
    echo "VSYNC: $pass passed, $fail failed"; exit 1
fi
K="$TMPD/k.mb"

bash tools/mkfsfi/mkfs.sh build "$TMPD/disk.img" 4096 /lib/ \
    /lib/mono.ttf=assets/osum-mono.ttf /lib/sans.ttf=assets/osum-sans.ttf \
    > "$TMPD/mkfs.txt" 2>&1 \
    && ok "Abbild mit beiden Schriften gebaut" \
    || { bad "mkfs.py failed"; sed 's/^/        /' "$TMPD/mkfs.txt"; }

GRUND="nokbd noproc nofs"

ruhe() { # extra ausgabe [sekunden]
    local extra=$1 aus=$2 sek=${3:-6}
    cp -f "$TMPD/disk.img" "$TMPD/live.img"
    timeout 150 $QEMU_X86 -smp 2 -kernel "$K" -m 256 \
        -append "gfx wm wmhold wmsig wmruhe wighalt=$sek $extra $GRUND" \
        -serial "file:$aus" -display none -no-reboot \
        -vga std -global VGA.edid=off \
        -drive "file=$TMPD/live.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    return 0
}

echo "== 1b. beam sync rule against a simulated raster =="
cp kernel/drv/gpu/beamrule.fi tools/vsync/beamsim.fi "$TMPD/"
if (cd "$TMPD" && $FIRNC --profile=app beamsim.fi -o beamsim > sim.log 2>&1 && ./beamsim > sim.txt); then
    A=$(zahl "$TMPD/sim.txt" '^accepted=[0-9]+')
    T=$(zahl "$TMPD/sim.txt" '^torn=[0-9]+')
    FS=$(zahl "$TMPD/sim.txt" '^full_screen=[0-9]+')
    AT=$(zahl "$TMPD/sim.txt" '^anywhere_torn=[0-9]+')
    [ "${AT:-0}" -gt 0 ] && ok "counter-proof: starting anywhere tears ($AT cases)" || bad "the simulation cannot see a tear"
    [ "${A:-0}" -gt 0 ] && [ "${T:-1}" -eq 0 ] && ok "no accepted start tears ($A accepted)" || bad "accepted starts tear: ${T:-?} of ${A:-?}"
    [ "${FS:-0}" -gt 0 ] && ok "a full-screen copy can be hidden ($FS starts)" || bad "full screen is never accepted"
else
    bad "the beam rule simulation does not build or run"
    head -12 "$TMPD/sim.log" | sed 's/^/        /'
fi

echo "== 2. the tear test: three stages =="
ruhe "nopresent noflip" "$TMPD/r0.txt"
R0=$(zahl "$TMPD/r0.txt" 'risse=[0-9]+')
L0=$(zahl "$TMPD/r0.txt" 'liest=[0-9]+')
ruhe "vsync noflip" "$TMPD/r1.txt"
R1=$(zahl "$TMPD/r1.txt" 'risse=[0-9]+')
L1=$(zahl "$TMPD/r1.txt" 'liest=[0-9]+')
C1=$(zahl "$TMPD/r1.txt" 'comp=[0-9]+')
P1=$(zahl "$TMPD/r1.txt" 'pres=[0-9]+')
ruhe "vsync flip" "$TMPD/r2.txt"
R2=$(zahl "$TMPD/r2.txt" 'risse=[0-9]+')
L2=$(zahl "$TMPD/r2.txt" 'liest=[0-9]+')
F2=$(zahl "$TMPD/r2.txt" 'flips=[0-9]+')
FL=$(zahl "$TMPD/r2.txt" 'flip=[0-9]+')

echo "        without anything  reads=${L0:-?}  tears=${R0:-?}"
echo "        collect only      reads=${L1:-?}  tears=${R1:-?}  comp=${C1:-?} pres=${P1:-?}"
echo "        + Seitenwechsel liest=${L2:-?}  risse=${R2:-?}  flips=${F2:-?}"

[ "${R0:-0}" -gt 0 ] 2>/dev/null \
    && ok "without a frame limit it tears ($R0 torn readings) -- the test can trigger" \
    || bad "NO tear found without a frame limit -- the tear test measures nothing"

[ "${L2:-0}" -gt 50000 ] 2>/dev/null \
    && ok "the reader read densely ($L2 readings)" \
    || bad "too few readings ($L2) -- the test would not hit the transfer"

[ "${R1:-0}" -gt 0 ] 2>/dev/null \
    && ok "collecting alone does NOT remove the tearing ($R1) -- the page flip is needed" \
    || echo "    note -- collecting alone gave tears=$R1 (on this machine)"

if [ "${FL:-0}" = "1" ]; then
    [ "${R2:-1}" -eq 0 ] 2>/dev/null \
        && ok "MIT Seitenwechsel: 0 Risse in $L2 Ablesungen" \
        || bad "with page flip still $R2 tears"
else
    bad "the page switch did not happen (flip=$FL)"
fi

echo "== 3. the frame time stays under 16 ms =="
for RES in 1280x800 1920x1080; do
    cp -f "$TMPD/disk.img" "$TMPD/live.img"
    timeout 150 $QEMU_X86 -kernel "$K" -m 512 \
        -append "gfx wm wmhold vsync flip fbres=$RES wighalt=3 $GRUND" \
        -serial "file:$TMPD/res.txt" -display none -no-reboot \
        -vga std -global VGA.edid=off \
        -drive "file=$TMPD/live.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    US=$(grep -a 'wmbench2: compose full=' "$TMPD/res.txt" \
        | tail -1 | grep -oE 'full=[0-9]+' | grep -oE '[0-9]+')
    FLP=$(zahl "$TMPD/res.txt" 'flip=[0-9]+')
    if [ -n "$US" ] && [ "$US" -lt 16000 ] 2>/dev/null; then
        ok "$RES: ein Vollbild in ${US} us (Budget 16000), flip=$FLP"
    else
        bad "$RES: Vollbild ${US:-?} us"
    fi
done

echo "== 4. die Fensterbewegung =="
lauf_anim() { # extra ausgabe
    cp -f "$TMPD/disk.img" "$TMPD/live.img"
    timeout 150 $QEMU_X86 -kernel "$K" -m 256 \
        -append "gfx wm wmhold wmanim vsync flip wighalt=6 $1 $GRUND" \
        -serial "file:$2" -display none -no-reboot \
        -vga std -global VGA.edid=off \
        -drive "file=$TMPD/live.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
}
lauf_anim "" "$TMPD/a1.txt"
A1=$(zahl "$TMPD/a1.txt" 'anim=[0-9]+')
FR1=$(zahl "$TMPD/a1.txt" 'frames=[0-9]+')
lauf_anim "noanim" "$TMPD/a0.txt"
A0=$(zahl "$TMPD/a0.txt" 'anim=[0-9]+')
FR0=$(zahl "$TMPD/a0.txt" 'frames=[0-9]+')
W0=$(grep -a 'wm: wins n=' "$TMPD/a0.txt" | tail -1)

echo "        mit Bewegung  anim=${A1:-?} frames=${FR1:-?}"
echo "        without (noanim) anim=${A0:-?} frames=${FR0:-?}"

[ "${A1:-0}" -ge 2 ] 2>/dev/null \
    && ok "two movements ran (open and close)" \
    || bad "there were not two movements (anim=$A1)"
[ "${FR1:-0}" -ge 10 ] 2>/dev/null \
    && ok "$FR1 intermediate frames -- the movement really has steps" \
    || bad "only ${FR1:-0} intermediate frames -- that is a jump"
[ "${FR0:-1}" -eq 0 ] 2>/dev/null \
    && ok "COUNTER-PROOF noanim: not a single intermediate frame" \
    || bad "with noanim there were intermediate frames anyway: $FR0"
echo "$W0" | grep -q 'n=1' \
    && ok "GEGENPROBE noanim: derselbe Endzustand ($W0)" \
    || bad "with noanim it ends differently: $W0"

echo "== 5. the frugality of round UHRWERK remains =="
cp -f "$TMPD/disk.img" "$TMPD/live.img"
timeout 150 $QEMU_X86 -kernel "$K" -m 256 \
    -append "gfx wm wmhold wighalt=10 $GRUND" \
    -serial "file:$TMPD/u.txt" -display none -no-reboot \
    -vga std -global VGA.edid=off \
    -drive "file=$TMPD/live.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
UC=$(zahl "$TMPD/u.txt" 'comp=[0-9]+')
UH=$(zahl "$TMPD/u.txt" 'halt=[0-9]+')
# The start-up window animation draws as many frames as the host manages to render in its duration;
# those are movement, not idle drawing.
UF=$(zahl "$TMPD/u.txt" 'frames=[0-9]+')
UP=$(grep -a 'wm: composites=' "$TMPD/u.txt" | tail -1)
if [ -n "$UC" ] && [ -n "$UH" ] && [ "$UH" -gt 0 ] 2>/dev/null; then
    RATE=$(((UC - ${UF:-0}) / UH))
    [ "$RATE" -le 20 ] \
        && ok "without input ${RATE} draws per second ($UC draws, ${UF:-0} of them animation frames, in ${UH}s) -- frugal as before" \
        || bad "without input ${RATE}/s -- the frugality is gone"
else
    bad "the rate could not be read"
fi
echo "        $UP"

echo "== 6. the control: without the words nothing changes =="
V0=$(zahl "$TMPD/u.txt" 'vsync=[0-9]+')
P0=$(zahl "$TMPD/u.txt" 'pres=[0-9]+')
[ "${V0:-1}" -eq 0 ] 2>/dev/null && [ "${P0:-1}" -eq 0 ] 2>/dev/null \
    && ok "without the word vsync: no frame limit, no transfer over it (vsync=$V0 pres=$P0)" \
    || bad "without the word the frame limit was on anyway (vsync=$V0 pres=$P0)"

echo "VSYNC: $pass passed, $fail failed"
[ "$fail" -eq 0 ] || exit 1
exit 0
