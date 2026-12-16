# SPDX-License-Identifier: GPL-2.0-only
# Sourced by tools/sam/run.sh (needs ok/bad/has/hasnot, $D, $OSUM_QEMU_ACCEL, $D/k0.img, $D/d.img).
#
# MEASURES: SAM UART absent from the PCI space (no QEMU PCI device), found only through the real Surface Laptop 4
# AML: SSH._CRS resource source UA00 -> UM00/UC00 in the platform NVS -> shadow config space -> BAR0. The kernel must
# compute and log the MMIO address that tools/sam/hidblob.py planted.
# DOES NOT MEASURE: traffic over that UART (QEMU has no memory-mapped 16550 on x86; the BAR is plain RAM).
# NEGATIVE CONTROLS: UART disabled in the NVS (nothing found); optional SAM_BASE_KERNEL = kernel built before the
# hidden-mode change (must find nothing even with the hidden state present).

SL4_WORDS="osum vfs bus gfx wm wig desk wmshell wmdauer wigapp=/bin/sh,/t/s.sh wighalt=30 r3alle nokbd"

runhidden() { # name case kernel
    local name=$1 case=$2 kernel=$3
    eval "$(python3 -I tools/sam/hidblob.py "$D/hb-$name" "$case")"
    cp "$D/d.img" "$D/d-$name.img"
    local tables=()
    local f
    for f in "$D"/prep-sl4/*.aml; do tables+=(-acpitable "file=$f"); done
    timeout 150 qemu-system-x86_64 -accel "$OSUM_QEMU_ACCEL" -smp 1 -kernel "$kernel" -m 4096 "${tables[@]}" \
        -device "loader,file=$D/hb-$name/pnva.bin,addr=$PNVA_ADDR,force-raw=on" \
        -device "loader,file=$D/hb-$name/cfg.bin,addr=$CFG_ADDR,force-raw=on" \
        -vga std -append "$SL4_WORDS" \
        -serial "file:$D/o-$name.txt" -display none -no-reboot \
        -drive "file=$D/d-$name.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1 &
    local qpid=$!
    local w=0
    while [ $w -lt 150 ] && kill -0 "$qpid" 2>/dev/null && ! grep -qa '==END==' "$D/o-$name.txt" 2>/dev/null; do sleep 1; w=$((w+1)); done
    kill "$qpid" 2>/dev/null
    wait "$qpid" 2>/dev/null
    tr -cd '\11\12\15\40-\176' < "$D/o-$name.txt" > "$D/$name.klar"
}

echo "== 4. SAM UART hidden from PCI, real SL4 tables =="
rm -rf "$D/prep-sl4"
python3 -I tools/acpi/prep_corpus.py tools/acpi/real/surface-laptop-4 "$D/prep-sl4" > /dev/null
runhidden hidden hidden "$D/k0.img"
has "$D/hidden.klar" "sam.acpi look=ok uart=UA00 mode=2 cfg=0x000096c00000" "AML: SSH resource source UA00, hidden mode, shadow config address"
has "$D/hidden.klar" "sam.sum state=no-ec via=acpi mmio=0x000096c10000" "UART found via acpi at the BAR0 from the shadow config"
has "$D/hidden.klar" "baud=4000000" "baud 4000000 from SSH.PSBR"
has "$D/hidden.klar" "id=0xa0a88086" "shadow config id read"
has "$D/hidden.klar" "sam.uart.reset 0x00000007" "LPSS private reset released through the computed MMIO"
runhidden off off "$D/k0.img"
has "$D/off.klar" "sam.acpi look=no-cfg" "control UART disabled in NVS: no config address"
has "$D/off.klar" "sam.sum state=no-uart via=no-func" "control UART disabled in NVS: no UART found"
if [ -n "${SAM_BASE_KERNEL:-}" ]; then
    runhidden base hidden "$SAM_BASE_KERNEL"
    has "$D/base.klar" "input: sam state=3" "control kernel without hidden mode: no UART (state 3)"
    hasnot "$D/base.klar" "via=acpi" "control kernel without hidden mode: no acpi route"
fi
