#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate gcbridge (QEMU): the generic GPU core driven by a linuxkpi DRM driver module instead of the native refgpu.
# The fake driver (compat/linuxkpi/gembridge/qemu/fakegc.c) binds a QEMU pci-testdev, registers as the core's backend,
# owns a buffer through the GEM bridge and executes jobs; the whole tools/drm/t_gpucore.c suite then runs against it.
# Env: KERNEL=<prebuilt .mb>, GCB_MUTANT=0 (skip the mutant kernel), GCB_KEEP=<dir> (keep the serial logs).
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
firnenv_need_firnc1
. tools/lib/mutant.sh
. tools/lib/qemu.sh
. tools/lib/summary.sh; summary_begin GCBRIDGE-GATE
ROOT=$(pwd)
D=$(mktemp -d)
TREES=()
cleanup() { for t in "${TREES[@]}"; do git worktree remove --force "$t" > /dev/null 2>&1; done; rm -rf "$D"; summary_guard; }
trap cleanup EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$*"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$*"; }
fin() {
    [ -z "${GCB_KEEP:-}" ] || { mkdir -p "$GCB_KEEP" && cp "$D"/*.klar "$GCB_KEEP"/ 2>/dev/null; }
    summary_emit "$pass" "$fail"; exit $?
}
CPU=(); [ "$OSUM_QEMU_ACCEL" = kvm ] && CPU=(-cpu host)
CHECKS=$(cat tools/drm/gpucore-checks.txt)
PROGS="sh cat echo drvctl sleep"
BUILD=compat/linuxkpi/gembridge/qemu/build.sh

build_kernel() {
    local tree=$1 out=$2
    (cd "$tree" && bash tools/build-kernel.sh "$out" --stufe 0) > "$out.txt" 2>&1
}

bash $BUILD "$D/pkg" > "$D/build.txt" 2>&1 && ok "fake driver builds against the shim, closure ok, modules signed" || { bad "fake driver"; tail -5 "$D/build.txt"; fin; }
PKG="$D/pkg/pkg/lkpi-fakegc"
mkdir -p "$D/bin"
bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/p.txt" 2>&1 && ok "programs build" || { bad "programs"; head -5 "$D/p.txt"; fin; }
musl-gcc -static -O2 -DGC_BACKEND_LKPI -o "$D/bin/t_gpucore" tools/drm/t_gpucore.c 2> "$D/cc.txt" && ok "test program builds (LKPI expectations)" || { bad "test program"; head -5 "$D/cc.txt"; fin; }
if [ -n "${KERNEL:-}" ]; then cp "$KERNEL" "$D/k.mb"; ok "kernel supplied"; else
    build_kernel "$ROOT" "$D/k.mb" && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.mb.txt"; fin; }
fi

# An installed package binds by itself a few seconds after boot ("drvctl load" in that window answers busy).
LOAD=$'echo ==LOAD==\nsleep 10\necho ==KLOG==\ncat /proc/klog\n'
TEST=$'echo ==TEST==\n/bin/t_gpucore\n'
UNLOAD=$'echo ==UNLOAD==\ndrvctl unload lkpi-fakegc\necho ==AFTER==\n/bin/t_gpucore\n'
printf '%s%s%s%secho ==END==\n' "$LOAD" "$TEST" "$UNLOAD" > "$D/full.sh"
printf '%secho ==END==\n' "$TEST" > "$D/bare.sh"
printf 'tiers=native+compat\n' > "$D/drvstore.conf"

mkimg() { # <name> <script> <with-package: 1|0>
    local files="" f
    if [ "$3" = 1 ]; then
        files="/lib/drivers/ /lib/drivers/lkpi-fakegc/"
        for f in $(ls "$PKG"); do files="$files /lib/drivers/lkpi-fakegc/$f=$PKG/$f"; done
    fi
    bash tools/mkfsfi/mkfs.sh build "$D/d-$1.img" 20000 /lib/ /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ \
        $(for p in $PROGS; do echo "/bin/$p=$D/bin/$p.elf"; done) "/bin/t_gpucore=$D/bin/t_gpucore" \
        "/t/s.sh=$2" "/etc/drvstore.conf=$D/drvstore.conf" $files > "$D/mkfs-$1.txt" 2>&1 || tail -3 "$D/mkfs-$1.txt"
}
runvm() { # <name> <kernel> <script> <with-package: 1|0>
    local name=$1 pid i=0
    mkimg "$name" "$3" "$4"
    timeout 170 $QEMU_X86 "${CPU[@]}" -smp 1 -kernel "$2" -m 512 -vga none -display none -device pci-testdev \
        -append "osum vfs script=sh /t/s.sh;exit" -serial "file:$D/$name.ser" -no-reboot \
        -drive "file=$D/d-$name.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$D/$name.qemu" 2>&1 &
    pid=$!
    while [ $i -lt 680 ]; do
        grep -qa "==END==" "$D/$name.ser" 2>/dev/null && break
        kill -0 $pid 2>/dev/null || break
        sleep 0.25; i=$((i+1))
    done
    kill $pid 2>/dev/null; wait $pid 2>/dev/null
    tr -cd '\11\12\15\40-\176' < "$D/$name.ser" > "$D/$name.klar"
    rm -f "$D/d-$name.img"
}
# Text between two marker lines of the guest script.
section() { awk -v a="==$2==" -v b="==$3==" 'index($0, b) { f = 0 } f { print } index($0, a) { f = 1 }' "$D/$1.klar"; }
verdict() { section "$1" "$2" "$3" | grep -a "^T t_gpucore\.$4 " | tail -1; }
passes() { case "$(verdict "$1" "$2" "$3" "$4")" in *" PASS"*) return 0 ;; *) return 1 ;; esac; }
runs() { grep -ac "lkpi: gc run job" "$D/$1.klar"; }

runvm new "$D/k.mb" "$D/full.sh" 1
has() { grep -qaF -- "$2" "$D/$1.klar"; }
has new "==END==" && ok "new: script ran to the end" || bad "new: script did not finish"
has new "EXCEPTION" && bad "new: kernel exception" || ok "new: no kernel exception"
has new "lkpi: gc wc window mapped" && ok "new: ioremap_wc of the BAR mapped" || bad "new: ioremap_wc refused"
# r1708: init stage S_CORE programs PAT entry 4 as WC even without a frame buffer, so the WC window carries the PAT bit
# of a 2 MiB entry (0x1000) and neither PCD|PWT (0x18, the UC fallback) nor nothing (WB).
has new "pat: index 4 WC" && ok "new: PAT entry 4 programmed as WC at boot" || bad "new: no PAT WC line at boot"
wcline=$(section new KLOG TEST | grep -a "ioremap attr, window cache bits" | tail -1)
case "$wcline" in *"bits:0x1 0x1000"*) ok "new: WC request got a real WC window ($wcline)" ;; *) bad "new: window cache bits: '$wcline'" ;; esac
has new "lkpi: gc backend registered, ring bo handle" && ok "new: driver registered as backend and owns a core buffer through the bridge" || bad "new: no registration line"
for t in $CHECKS; do
    passes new TEST UNLOAD "$t" && ok "new: $t" || bad "new: $t: $(verdict new TEST UNLOAD "$t" || true)"
done
section new TEST UNLOAD | grep -qa GCT_DONE && ok "new: suite ran to the end" || bad "new: suite did not finish"
[ "$(runs new)" -ge 5 ] && ok "new: the module executed the jobs ($(runs new) run hooks)" || bad "new: run hook called $(runs new) times"
has new "lkpi: gc reset queue" && ok "new: hung job reset reached the module" || bad "new: no reset in the module"
has new "lkpi: gc backend removed, 0 buffers leaked" && ok "unload: backend revoked, no buffer leaked" || bad "unload: no clean removal line"
passes new AFTER END gc_device_query && bad "unload: core still answers" || ok "unload: core reports no device again"

runvm bare "$D/k.mb" "$D/bare.sh" 0
passes bare TEST END gc_device_query && bad "counter-proof: core answers without a driver" || ok "counter-proof: without the module the core reports no device"
[ "$(runs bare)" = 0 ] && ok "counter-proof: no job runs without the module" || bad "counter-proof: jobs ran without the module"

if [ "${GCB_MUTANT:-1}" = 1 ]; then
    tree="$D/tree-nohook"
    if mutant_tree "$tree" kernel/gfx/drm/gpucore/gcbridge.fi register_c "return 0"; then
        TREES+=("$tree")
        build_kernel "$tree" "$D/nohook.mb" && ok "mutant kernel (register hook refuses) builds" || bad "mutant kernel build"
        runvm nohook "$D/nohook.mb" "$D/full.sh" 1
        has nohook "lkpi: gc backend registration failed" && ok "mutant: the module notices the refused registration" || bad "mutant: no failure line"
        passes nohook TEST UNLOAD gc_device_query && bad "mutant: core answers without a registered backend" || ok "mutant: gc_device_query red"
        [ "$(runs nohook)" = 0 ] && ok "mutant: no job runs" || bad "mutant: jobs ran"
    else bad "mutant tree"; fi
fi
fin
