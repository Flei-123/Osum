#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate gcbridge (QEMU): the generic GPU core driven by a linuxkpi DRM driver module instead of the native refgpu.
# The fake driver (compat/linuxkpi/gembridge/qemu) is a drm_device on the unmodified Linux DRM core. It binds a QEMU ivshmem-plain
# device (its 256 MiB BAR stands in for a graphics aperture),
# registers as the core's backend and executes jobs; the whole tools/drm/t_gpucore.c suite then runs against it. At probe it uses
# its own device like two programs would (files, handles, flink, PRIME, sync objects, vblank): that part also runs on the host,
# where broken variants of the shim must fail it.
# Env: KERNEL=<prebuilt .mb>, GCB_MUTANT=0 (skip the mutant kernel), GCB_KEEP=<dir> (keep the serial logs).
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
firnenv_need_firnc1
. tools/lib/mutant.sh
. tools/lib/qemu.sh
. tools/lib/summary.sh; summary_begin GCBRIDGE-GATE
. compat/linuxkpi/flags.sh
. compat/linuxkpi/drmobjs.sh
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
DRM_CHECKS=40
CHECKS=$(cat tools/drm/gpucore-checks.txt)
PROGS="sh cat echo drvctl sleep"
BUILD=compat/linuxkpi/gembridge/qemu/build.sh

build_kernel() {
    local tree=$1 out=$2
    (cd "$tree" && bash tools/build-kernel.sh "$out" --stufe 0) > "$out.txt" 2>&1
}

export LKPI_TREE; LKPI_TREE=$(lkpi_drm_tree "$D" 2> "$D/fetch.txt") || { bad "fetch drmtree"; tail -3 "$D/fetch.txt"; fin; }
LKPI_BASE_OBJS="$D/base" bash $BUILD "$D/pkg" > "$D/build.txt" 2>&1 && ok "fake driver builds against the shim, closure ok, modules signed" || { bad "fake driver"; tail -5 "$D/build.txt"; fin; }
PKG="$D/pkg/pkg/lkpi-fakegc"

# drm_checks <log> <who>: every self-check of the driver on its drm_device ran and passed, and Linux itself complained about nothing.
drm_checks() {
    local good; good=$(grep -ao "lkpi: drmcheck [a-z_]* ok$" "$1" | sort -u | wc -l)
    [ "$good" = $DRM_CHECKS ] && ! grep -qa "drmcheck .* FAIL\|lkpi: WARNING" "$1" && ok "$2: $good checks on the real drm_device (handles, flink, PRIME, syncobj, vblank)" \
        || { bad "$2: $good of $DRM_CHECKS drm_device checks"; grep -a "drmcheck .* FAIL\|lkpi: WARNING" "$1" | head -5; }
}
host_clean() { grep -qF "gc backend removed, 0 buffers leaked" "$1" && grep -qF "gcbackend=0 gcbuffers=0" "$1" && grep -qF "harness: exit gc open=0 freedenied=0 windows=0" "$1"; }
lkpi_drm_setup fakegc compat/linuxkpi/shim "$LKPI_TREE" "$D/stage"
lkpi_link_harness "$D/pkg/linuxkpi.o" "$D/pkg/fakegc_drv.o" "$D/harness" > "$D/hc.txt" 2>&1 || { bad "host harness"; tail -5 "$D/hc.txt"; fin; }
timeout 60 "$D/harness" gc > "$D/host.txt" 2>&1
drm_checks "$D/host.txt" "host"
host_clean "$D/host.txt" && ok "host: unload gives back every core buffer and frame" || bad "host: unload is not clean"
timeout 60 "$D/harness" gcrefused > "$D/refused.txt" 2>&1
grep -qF "lkpi: gc backend registration failed -16" "$D/refused.txt" && grep -qF "gcbackend=0 gcbuffers=0" "$D/refused.txt" && ! grep -qF "lkpi: WARNING" "$D/refused.txt" \
    && ok "host: a refused registration undoes the whole probe" || bad "host: refused registration"
# host_mutant <name> <file below shim/> <sed expression>: one rule of the shim is broken; the checks or the unload must show it.
host_mutant() {
    local m="$D/hm"
    lkpi_drm_mutant "$m" "$D/base" "$2" "$3" > "$D/hm.txt" 2>&1 && lkpi_drm_link_base "$m/objs" "$m/kpi.o" \
        && lkpi_link_harness "$m/kpi.o" "$D/pkg/fakegc_drv.o" "$m/harness" >> "$D/hm.txt" 2>&1 || { bad "host mutant '$1' does not build"; tail -3 "$D/hm.txt"; return; }
    timeout 60 "$m/harness" gc > "$m/r.txt" 2>&1
    if host_clean "$m/r.txt" && ! grep -qa "drmcheck .* FAIL\|lkpi: WARNING" "$m/r.txt"; then bad "host mutant '$1' passes"; else ok "counter-proof: host mutant '$1' is caught"; fi
}
host_mutant "release leaks the core buffer" drmrt/gem.c 's/lkpi_gem_put(gone->core);/(void)gone;/'
host_mutant "mmap offset ignores the core" drmrt/gem.c 's/= offset >> PAGE_SHIFT;/= 1;/'
host_mutant "map_dumb keeps its reference" drmrt/gem.c '/^int lkpi_drm_gem_dumb_map_offset/,$s/^\tdrm_gem_object_put(obj);//'
host_mutant "closing a descriptor keeps the file" drmrt/files.c '/^int close_fd/,/^}/s/^\tfput(file);/\t(void)file;/'
host_mutant "dma-buf release forgets the exporter" drmrt/dmabuf.c 's/^\t\tdmabuf->ops->release(dmabuf);/\t\t(void)dmabuf;/'
host_mutant "devm releases do not run at unload" src/pci.c 's/^\tlkpi_devres_release(&device.dev);//'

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
    timeout 170 $QEMU_X86 "${CPU[@]}" -smp 1 -kernel "$2" -m 512 -vga none -display none \
        -object memory-backend-ram,id=aperture,size=256M,share=on -device ivshmem-plain,memdev=aperture \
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
has new "lkpi: gc aperture 256 MiB ok" && ok "new: a 256 MiB BAR maps in one piece, both ends readable and writable" || bad "new: 256 MiB BAR: $(grep -a 'gc aperture' "$D/new.klar" | tail -1)"
has new "lkpi: gc wc window mapped" && ok "new: ioremap_wc of the BAR mapped" || bad "new: ioremap_wc refused"
# r1708: init stage S_CORE programs PAT entry 4 as WC even without a frame buffer, so the WC window carries the PAT bit
# of a 2 MiB entry (0x1000) and neither PCD|PWT (0x18, the UC fallback) nor nothing (WB).
has new "pat: index 4 WC" && ok "new: PAT entry 4 programmed as WC at boot" || bad "new: no PAT WC line at boot"
wcline=$(section new KLOG TEST | grep -a "ioremap attr, window cache bits" | tail -1)
case "$wcline" in *"bits:0x1 0x1000"*) ok "new: WC request got a real WC window ($wcline)" ;; *) bad "new: window cache bits: '$wcline'" ;; esac
drm_checks "$D/new.klar" "new"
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
