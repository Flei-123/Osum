#!/usr/bin/env bash
# Gate presrace (r1686): a second presenter on the idle CPUs races the frame loop (boot word wmrace).
# The wmsig reader compares the window signature at the top and bottom edge of the FRONT page; a torn
# reading means a page was shown half composed or stale. Counter-proof: nopreslock presents without the
# compose lock and must tear, otherwise the test measures nothing.
set -u

cd "$(dirname "$0")/../.." || exit 1
. tools/lib/qemu.sh
. tools/lib/firnenv.sh

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT

pass=0
fail=0
ok() { echo "    ok  -- $1"; pass=$((pass + 1)); }
bad() { echo "    NOT -- $1"; fail=$((fail + 1)); }
num() { grep -aoE "$2" "$1" 2>/dev/null | tail -1 | grep -oE '[0-9]+' | tail -1; }

# The racer spins on the busy lock and starves the reader, so the locked run reads far less than the
# unlocked one; below this the 0 tears would say nothing.
MIN_READS=1000

if ! command -v qemu-system-x86_64 >/dev/null 2>&1; then
    echo "PRESRACE: skipped, qemu-system-x86_64 is missing"
    exit 0
fi

echo "== 1. build =="
if ! bash tools/build-kernel.sh "$TMPD/k.mb" > "$TMPD/b.log" 2>&1; then
    bad "the kernel cannot be built"
    sed 's/^/        /' "$TMPD/b.log" | head -12
    echo "PRESRACE: $pass passed, $fail failed"; exit 1
fi
bash tools/mkfsfi/mkfs.sh build "$TMPD/disk.img" 4096 /lib/ \
    /lib/mono.ttf=assets/osum-mono.ttf /lib/sans.ttf=assets/osum-sans.ttf \
    > "$TMPD/mkfs.txt" 2>&1 || { bad "mkfs failed"; sed 's/^/        /' "$TMPD/mkfs.txt"; }

boot() { # extra_words serial_out
    cp -f "$TMPD/disk.img" "$TMPD/live.img"
    timeout 150 $QEMU_X86 -smp 3 -kernel "$TMPD/k.mb" -m 256 \
        -append "gfx wm wmhold wmsig wmruhe vsync flip wighalt=10 $1 nokbd noproc nofs" \
        -serial "file:$2" -display none -no-reboot \
        -vga std -global VGA.edid=off \
        -drive "file=$TMPD/live.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    return 0
}

echo "== 2. frame loop plus racing presenters =="
for run in base:"" race:"wmrace" unlocked:"wmrace nopreslock"; do
    name=${run%%:*}
    boot "${run#*:}" "$TMPD/$name.txt"
    eval "R_$name=\$(num \"\$TMPD/$name.txt\" 'risse=[0-9]+')"
    eval "L_$name=\$(num \"\$TMPD/$name.txt\" 'liest=[0-9]+')"
    eval "P_$name=\$(num \"\$TMPD/$name.txt\" 'flips=[0-9]+')"
    eval "echo \"        $name: reads=\${L_$name:-?} tears=\${R_$name:-?} flips=\${P_$name:-?}\""
done

[ "${R_unlocked:-0}" -gt 0 ] 2>/dev/null \
    && ok "COUNTER-PROOF nopreslock: unlocked racing presenters tear ($R_unlocked torn readings)" \
    || bad "no tear without the lock -- the race is not reproduced, the gate measures nothing"
[ "${L_race:-0}" -ge $MIN_READS ] 2>/dev/null \
    && ok "the reader read densely with the race on ($L_race readings)" \
    || bad "too few readings with the race on (${L_race:-?}, need $MIN_READS)"
[ "${R_race:-1}" -eq 0 ] 2>/dev/null \
    && ok "with the compose lock: 0 tears in $L_race readings while presenters race" \
    || bad "racing presenters still tear with the lock (${R_race:-?})"
[ "${R_base:-1}" -eq 0 ] 2>/dev/null \
    && ok "frame loop alone: 0 tears in ${L_base:-?} readings" \
    || bad "the frame loop alone tears (${R_base:-?})"

echo "PRESRACE: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
