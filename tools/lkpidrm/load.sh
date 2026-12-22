#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate lkpii915load: the unmodified i915 driver as a signed store package, loaded, probed and unloaded, on the host harness and in
# QEMU. QEMU has no Intel GPU, so the package is built with a test id: the driver binds the "edu" device and sees a Kaby Lake
# (8086:5916). It runs its real probe up to the first register read (the GVT-g check at BAR0+0x78000) and stops soon after: in QEMU
# because the edu BAR is smaller than the register window. On the host (16 MiB BAR, KBL config space) the probe runs to the end:
# host bridge through the chipset window, stolen memory and GGTT from the GPU's GMCH control; without the window it stops at
# "bridge device not found", with a zero GMCH control at the GGTT mapping. Unload undoes everything. QEMU's own trace is the witness for the register read, the q35 chipset ids for the kernel's window.
# Env: KERNEL=<prebuilt .mb>, LOAD_KEEP=<dir> (keep the logs).
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
firnenv_need_firnc1
. tools/lib/qemu.sh
. tools/lib/summary.sh; summary_begin LKPII915LOAD
. tools/lib/tmpdir.sh
. compat/linuxkpi/flags.sh
. compat/linuxkpi/drmobjs.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"; trap 'rm -rf "$D"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
fin() { [ -z "${LOAD_KEEP:-}" ] || { mkdir -p "$LOAD_KEEP" && cp "$D"/*.klar "$D"/*.trace "$D"/r-*.txt "$LOAD_KEEP"/ 2>/dev/null; }; summary_emit "$pass" "$fail" 22; exit $?; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is there" || ok "$3"; }
SHIM=compat/linuxkpi/shim
TEST_ID=0x8086,0x5916,0x030000
VGPU_CHECK=78000
FOUND="Found KABYLAKE/ULT (device ID 5916)"
STOP="failed to map registers"
GGTT_FAIL="Failed to map the ggtt page table"
STOLEN="Intel graphics stolen memory: 32 MiB at 0x7c000000"
NO_BRIDGE="bridge device not found"
ENOMEM=-12
# What QEMU's q35 board has at 00:00.0 and 00:1f.0.
QEMU_CHIPSET="chipset host bridge 8086:29c0, isa bridge 8086:2918"

export LKPI_TREE; LKPI_TREE=$(lkpi_drm_tree "$D" 2> "$D/fetch.txt") || { bad "fetch drmtree"; tail -3 "$D/fetch.txt"; fin; }
LKPI_TEST_PCI_ID=$TEST_ID LKPI_DRV_OBJS="$D/drv" bash compat/linuxkpi/build.sh "$D/m" i915 > "$D/build.txt" 2>&1 \
    && ok "i915 and the base module build, closure ok, signed ($(stat -c %s "$D/m/i915_drv.omod") bytes)" || { bad "build"; tail -5 "$D/build.txt"; fin; }

# On the host: the same two modules. The counter-proof is the same driver without the test id.
lkpi_drm_setup i915 "$SHIM" "$LKPI_TREE" "$D/stage"
lkpi_link_harness "$D/m/linuxkpi.o" "$D/m/i915_drv.o" "$D/harness" > "$D/hc.txt" 2>&1 || { bad "host harness"; tail -5 "$D/hc.txt"; fin; }
timeout 60 "$D/harness" ok > "$D/r-host.txt" 2>&1
has "$D/r-host.txt" "$FOUND" "host: i915 identifies the chip"
hasnot "$D/r-host.txt" "$NO_BRIDGE" "host: i915 reads the host bridge through the chipset window"
has "$D/r-host.txt" "$STOLEN" "host: stolen memory comes from the GPU's GMCH control and BSM"
has "$D/r-host.txt" "Initialized i915" "host: the probe runs to the end"
has "$D/r-host.txt" "harness: exit ok open=0 freedenied=0" "host: every frame returned after unload"
# The registers are fake, so i915 warns about hardware that does not answer; a warning from the shim itself is a shim fault
# (a modeset lock taken twice on the one stack spins forever).
hasnot "$D/r-host.txt" "lkpi: WARNING drmrt/" "host: the shim complains about nothing"
timeout 60 "$D/harness" ok nochipset > "$D/r-nochipset.txt" 2>&1
has "$D/r-nochipset.txt" "$NO_BRIDGE" "counter-proof: without the chipset window i915 finds no host bridge"
timeout 60 "$D/harness" ok nogmch > "$D/r-nogmch.txt" 2>&1
has "$D/r-nogmch.txt" "$GGTT_FAIL" "counter-proof: a zero GMCH control gives no GGTT"
hasnot "$D/r-nogmch.txt" "graphics stolen memory" "counter-proof: and no stolen memory"
lkpi_cc_drvmain "$D/drv/drvmain.o" i915 && ld -r -o "$D/noid.o" "$D/drv"/*.o && lkpi_link_harness "$D/m/linuxkpi.o" "$D/noid.o" "$D/noid" > "$D/hc.txt" 2>&1 || bad "driver without the test id does not link"
timeout 60 "$D/noid" ok > "$D/r-noid.txt" 2>&1
grep -qF "no matching device 1234:1111" "$D/r-noid.txt" && ! grep -qF "$FOUND" "$D/r-noid.txt" && ok "counter-proof: without the test id i915 does not bind" || bad "counter-proof: driver without the test id"
rm -rf "$D/drv"

python3 -I tools/drvstore/mkpkg.py build "$D/pkg" --name lkpi-i915 --module "$D/m/i915_drv.omod" --requires "$D/m/linuxkpi.omod" \
    --tier compat --rank 5 --rights pci-cfg,mmio,irq,dma,fw --match "pci 1234:11e8" > "$D/pack.txt" 2>&1 && ok "store package built" || { bad "package"; tail -3 "$D/pack.txt"; fin; }
PKG="$D/pkg/lkpi-i915"
PROGS="sh cat echo drvctl sleep"
mkdir -p "$D/bin"
bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/p.txt" 2>&1 && ok "programs build" || { bad "programs"; head -5 "$D/p.txt"; fin; }
if [ -n "${KERNEL:-}" ]; then cp "$KERNEL" "$D/k.mb"; ok "kernel supplied"; else
    bash tools/build-kernel.sh "$D/k.mb" --stufe 0 > "$D/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.txt"; fin; }
fi
printf '%s\n' 'echo ==START==' 'sleep 15' 'echo ==AGAIN==' 'drvctl load lkpi-i915' 'sleep 2' 'drvctl list' 'cat /proc/modules' 'echo ==END==' > "$D/s.sh"
printf 'tiers=native+compat\n' > "$D/drvstore.conf"
files="/lib/drivers/ /lib/drivers/lkpi-i915/"
for f in $(ls "$PKG"); do files="$files /lib/drivers/lkpi-i915/$f=$PKG/$f"; done
bash tools/mkfsfi/mkfs.sh build "$D/d.img" 40000 /lib/ /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ \
    $(for p in $PROGS; do echo "/bin/$p=$D/bin/$p.elf"; done) "/t/s.sh=$D/s.sh" "/etc/drvstore.conf=$D/drvstore.conf" $files > "$D/mkfs.txt" 2>&1 || tail -3 "$D/mkfs.txt"
CPU=(); [ "$OSUM_QEMU_ACCEL" = kvm ] && CPU=(-cpu host)
timeout 170 $QEMU_X86 "${CPU[@]}" -machine q35 -smp 1 -kernel "$D/k.mb" -m 768 -vga none -display none -device edu -nic none \
    -append "osum vfs script=sh /t/s.sh;exit" -serial "file:$D/vm.ser" -no-reboot -trace "memory_region_ops_read,file=$D/vm.trace" \
    -drive "file=$D/d.img,format=raw,if=ide,index=0" -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$D/vm.qemu" 2>&1
tr -cd '\11\12\15\40-\176' < "$D/vm.ser" > "$D/vm.klar"
grep -a "edu-mmio" "$D/vm.trace" > "$D/edu.trace"
has "$D/vm.klar" "==END==" "vm: script ran to the end"
hasnot "$D/vm.klar" "EXCEPTION" "vm: no kernel exception"
has "$D/vm.klar" "$FOUND" "vm: i915 loaded and identified the chip"
has "$D/vm.klar" "$QEMU_CHIPSET" "vm: the module reads host bridge and ISA bridge of the board through the kernel"
head -1 "$D/edu.trace" | grep -qi "addr 0x[0-9a-f]*$VGPU_CHECK .*size" && ok "vm: first register access is the read at BAR0+0x$VGPU_CHECK ($(head -1 "$D/edu.trace" | grep -o 'addr.*size [0-9]*'))" || bad "vm: first register access: $(head -1 "$D/edu.trace")"
has "$D/vm.klar" "$STOP" "vm: probe stops at the 2 MiB register window (the edu BAR has 1 MiB)"
hasnot "$D/vm.klar" "lkpi: WARNING" "vm: Linux complains about nothing on the way out"
[ "$(grep -aoF "$FOUND" "$D/vm.klar" | wc -l)" -ge 2 ] && ok "vm: a second load runs the whole probe again" || bad "vm: the package cannot be loaded again"
has "$D/vm.klar" "load lkpi-i915 failed" "vm: drvctl reports the failed probe as a failed load"
hasnot "$D/vm.klar" "load lkpi-i915 ok" "vm: no success answer for a probe that failed"
fin
