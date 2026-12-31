#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate drmfiles (QEMU): /dev/dri served by a Linux render driver module through the kernel's DRM core (kernel/gfx/drm/modfile).
# The driver is the fake GPU built as lkpi-fakeuapi (compat/linuxkpi/gembridge/qemu) on the unmodified Linux DRM core; ring 3
# (tools/drm/t_drmfiles.c) drives VERSION, GETPARAM, GEM create/mmap/close, PRIME, syncobj, sync_file, events, and unload.
# Counter-proofs: the same programs without the package, and mutants of the shim that must turn single checks red.
# Env: KERNEL=<prebuilt .mb>, DRMF_MUTANTS=0 (skip the shim mutants), DRMF_KEEP=<dir> (keep the serial logs).
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
firnenv_need_firnc1
. tools/lib/qemu.sh
. tools/lib/summary.sh; summary_begin DRMFILES-GATE
. compat/linuxkpi/flags.sh
. compat/linuxkpi/drmobjs.sh
D=$(mktemp -d)
cleanup() { rm -rf "$D"; summary_guard; }
trap cleanup EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$*"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$*"; }
fin() {
    [ -z "${DRMF_KEEP:-}" ] || { mkdir -p "$DRMF_KEEP" && cp "$D"/*.klar "$DRMF_KEEP"/ 2>/dev/null; }
    summary_emit "$pass" "$fail"; exit $?
}
CPU=(); [ "$OSUM_QEMU_ACCEL" = kvm ] && CPU=(-cpu host)
PROGS="sh cat echo drvctl sleep"
BUILD=compat/linuxkpi/gembridge/qemu/build.sh
SUITE="open_nodes version_card version_render version_kernel_pointer_refused getparam_vendor getparam_unknown_refused
getparam_kernel_pointer_refused getparam_unmapped_pointer_refused gem_mmap_core_buffer gem_mmap_core_without_handle_refused
gem_mmap_page_buffer gem_mmap_scattered_pages gem_mmap_many_buffers gem_mmap_page_without_handle_refused gem_close_keeps_mapped_buffer gem_close_twice_refused
gem_unmap_releases_buffer prime_share_core_buffer prime_fd_is_cloexec prime_share_page_buffer prime_import_pipe_refused
prime_export_unknown_refused dmabuf_seek_tells_size dmabuf_idle_is_readable dmabuf_mmap dmabuf_mmap_beyond_refused
dmabuf_sync dmabuf_export_sync_file syncobj_share syncobj_unsignaled_refused syncobj_signal_seen_by_importer
sync_file_poll_waits_for_fence syncobj_wait_deadline wait_leaves_files_usable
wait_relative_timeout wait_looks_again_early wait_relative_completes read_empty_is_eagain poll_empty_is_quiet read_blocks_until_event
poll_wakes_for_event shm_export_empty_refused shm_export_flags_refused shm_export_pipe_refused
shm_export_write_sealed_refused shm_export_dmabuf shm_export_scattered_pages shm_export_writes_back
shm_export_blocks_write_seal shm_export_outlives_descriptor closed_files_release_buffers"

export LKPI_TREE; LKPI_TREE=$(lkpi_drm_tree "$D" 2> "$D/fetch.txt") || { bad "fetch drmtree"; tail -3 "$D/fetch.txt"; fin; }
LKPI_BASE_OBJS="$D/base" LKPI_DRV_OBJS="$D/drv" bash $BUILD "$D/pkg" fakeuapi > "$D/build.txt" 2>&1 \
    && ok "driver package builds, closure ok, modules signed" || { bad "driver package"; tail -5 "$D/build.txt"; fin; }
PKG="$D/pkg/pkg/lkpi-fakeuapi"

mkdir -p "$D/bin"
bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/p.txt" 2>&1 && ok "programs build" || { bad "programs"; head -5 "$D/p.txt"; fin; }
musl-gcc -static -O2 -Wall -Werror -o "$D/bin/t_drmfiles" tools/drm/t_drmfiles.c 2> "$D/cc.txt" && ok "test program builds" || { bad "test program"; head -5 "$D/cc.txt"; fin; }
if [ -n "${KERNEL:-}" ]; then cp "$KERNEL" "$D/k.mb"; ok "kernel supplied"; else
    bash tools/build-kernel.sh "$D/k.mb" --stufe 0 > "$D/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.txt"; fin; }
fi

# An installed package binds by itself a few seconds after boot.
printf 'sleep 10\necho ==KLOG==\ncat /proc/klog\necho ==TEST==\n/bin/t_drmfiles\necho ==LOAD==\ncat /proc/gpu\nsleep 1\ncat /proc/gpu\necho ==HOLD==\n/bin/t_drmfiles hold &\nsleep 2\ndrvctl unload lkpi-fakeuapi\necho ==BUSY_DONE==\nsleep 8\ndrvctl unload lkpi-fakeuapi\necho ==AFTER==\n/bin/t_drmfiles gone\ncat /proc/gpu\necho ==KLOG2==\ncat /proc/klog\necho ==END==\n' > "$D/full.sh"
printf 'echo ==TEST==\n/bin/t_drmfiles\necho ==END==\n' > "$D/bare.sh"
printf 'sleep 10\necho ==TEST==\n/bin/t_drmfiles\necho ==END==\n' > "$D/mutant.sh"
printf 'tiers=native+compat\n' > "$D/drvstore.conf"

mkimg() { # <name> <script> <package dir or empty>
    local files="" f
    if [ -n "$3" ]; then
        files="/lib/drivers/ /lib/drivers/lkpi-fakeuapi/"
        for f in $(ls "$3"); do files="$files /lib/drivers/lkpi-fakeuapi/$f=$3/$f"; done
    fi
    bash tools/mkfsfi/mkfs.sh build "$D/d-$1.img" 20000 /lib/ /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ \
        $(for p in $PROGS; do echo "/bin/$p=$D/bin/$p.elf"; done) "/bin/t_drmfiles=$D/bin/t_drmfiles" \
        "/t/s.sh=$2" "/etc/drvstore.conf=$D/drvstore.conf" $files > "$D/mkfs-$1.txt" 2>&1 || tail -3 "$D/mkfs-$1.txt"
}
runvm() { # <name> <script> <package dir or empty>
    local name=$1 pid i=0
    mkimg "$name" "$2" "$3"
    timeout 170 $QEMU_X86 "${CPU[@]}" -smp 1 -kernel "$D/k.mb" -m 512 -vga none -display none -device pci-testdev \
        -append "osum vfs script=sh /t/s.sh;exit" -serial "file:$D/$name.ser" -no-reboot \
        -drive "file=$D/d-$name.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$D/$name.qemu" 2>&1 &
    pid=$!
    while [ $i -lt 640 ]; do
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
verdict() { grep -a "^T t_drmfiles\.$2 " "$D/$1.klar" | tail -1; }
passes() { case "$(verdict "$1" "$2")" in *" PASS"*) return 0 ;; *) return 1 ;; esac; }
has() { grep -qaF -- "$2" "$D/$1.klar"; }

runvm new "$D/full.sh" "$PKG"
has new "==END==" && ok "script ran to the end" || bad "script did not finish"
has new "EXCEPTION" && bad "kernel exception" || ok "no kernel exception"
has new "lkpi: /dev/dri served by fakegc" && ok "driver serves /dev/dri" || bad "driver did not take /dev/dri"
has new "lkpi: WARNING" && bad "the Linux core warned: $(grep -a 'lkpi: WARNING' "$D/new.klar" | head -1)" || ok "no warning of the Linux core"
section new KLOG TEST | grep -qa "fakegc: work ran without a caller" && ok "work of an unused driver runs (kernel tick)" || bad "work of an unused driver never ran"
for t in $SUITE; do
    passes new "$t" && ok "$t" || bad "$t: $(verdict new "$t")"
done
load_line() { section new "$1" "$2" | grep -a "^$3 " | tail -1 | cut -d' ' -f2-; }
[ "$(load_line LOAD HOLD gpu0.name)" = "Intel HD Graphics (KBL)" ] && [ "$(load_line LOAD HOLD gpu0.kind)" = 3 ] && ok "/proc/gpu names the module's GPU" || bad "/proc/gpu name: $(load_line LOAD HOLD gpu0.name)"
# The fake engine is busy a quarter of the time; one per mille is rounding.
util=$(load_line LOAD HOLD gpu0.util_pm); [ "${util:--1}" -ge 249 ] && [ "$util" -le 251 ] && ok "/proc/gpu shows the engine load the driver counts ($util per mille)" || bad "/proc/gpu load: '$util', want 250"
heap=$(load_line LOAD HOLD gpu0.driver_heap_bytes); [ "${heap:-0}" -gt 0 ] && ok "/proc/gpu shows the kernel memory the driver holds ($heap bytes)" || bad "/proc/gpu has no driver heap figure"
[ "$(load_line AFTER KLOG2 gpu.count)" = 0 ] && ok "after unload /proc/gpu reports no GPU" || bad "/proc/gpu after unload: count $(load_line AFTER KLOG2 gpu.count)"
has new "DRMF_DONE" && ok "suite ran to the end" || bad "suite did not finish"
section new HOLD BUSY_DONE | grep -qa "busy" && ok "unload refused while a descriptor is open" || bad "unload with an open descriptor: $(section new HOLD BUSY_DONE | tail -2)"
passes new core_serves_without_driver && ok "after unload the core answers on the node again" || bad "after unload: $(verdict new core_serves_without_driver)"
passes new core_refuses_driver_ioctl && ok "after unload the driver ioctls are gone" || bad "after unload: $(verdict new core_refuses_driver_ioctl)"

runvm bare "$D/bare.sh" ""
for t in version_render getparam_vendor gem_mmap_core_buffer gem_mmap_page_buffer prime_share_page_buffer sync_file_poll_waits_for_fence; do
    passes bare "$t" && bad "counter-proof: $t passes without the driver" || ok "counter-proof: $t is red without the driver"
done

# mutant_package <dir> <file below shim/> <sed expression> <driver module>: the package with a changed base module.
mutant_package() {
    lkpi_drm_setup fakegc compat/linuxkpi/shim "$LKPI_TREE" "$D/stage"
    lkpi_drm_mutant "$1" "$D/base" "$2" "$3" > "$1.txt" 2>&1 && lkpi_drm_link_base "$1/objs" "$1/linuxkpi.o" \
        && python3 -I tools/module/mkomod.py build "$1/linuxkpi.o" "$1/linuxkpi.omod" --name linuxkpi --abi 1 >> "$1.txt" 2>&1 \
        && python3 -I tools/drvstore/mkpkg.py build "$1/pkg" --name lkpi-fakeuapi --module "$4" \
            --requires "$1/linuxkpi.omod" --tier compat --rank 5 --rights pci-cfg,mmio,irq,dma --match "pci 1b36:0005" >> "$1.txt" 2>&1
}

# A failed probe must still run the driver's module_exit: the kernel frees the image right after module_init fails.
probe_fail_gate() {
    local drv="$D/pkg-fail/fakeuapi_drv.omod" m="$D/m-noteardown" exit_line="lkpi: gc driver exit"
    LKPI_OWN_DEFS=-DFAKEGC_PROBE_FAILS LKPI_BASE_OBJS="$D/base" LKPI_DRV_OBJS="$D/drv-fail" bash $BUILD "$D/pkg-fail" fakeuapi \
        > "$D/build-fail.txt" 2>&1 || { bad "package with a failing probe"; tail -5 "$D/build-fail.txt"; return; }
    printf 'sleep 10\necho ==KLOG==\ncat /proc/klog\necho ==END==\n' > "$D/fail.sh"
    runvm probefail "$D/fail.sh" "$D/pkg-fail/pkg/lkpi-fakeuapi"
    has probefail "EXCEPTION" && bad "kernel exception after a failed probe" || ok "no kernel exception after a failed probe"
    has probefail "lkpi: fakegc: probe failed" && has probefail "$exit_line" && ok "a failed probe runs the driver's exit" \
        || bad "a failed probe left the driver registered"
    mutant_package "$m" src/pci.c 's/^\t\tteardown(state);/\t\t(void)teardown;/' "$drv" || { bad "teardown mutant does not build"; tail -3 "$m.txt"; return; }
    runvm noteardown "$D/fail.sh" "$m/pkg/lkpi-fakeuapi"
    has noteardown "lkpi: fakegc: probe failed" && ! has noteardown "$exit_line" \
        && ok "counter-proof: without the teardown the driver's exit never runs" || bad "teardown mutant still runs the exit"
}
probe_fail_gate

# mutant <name> <file below shim/> <sed expression> <check that must turn red>
mutant() {
    local m="$D/m-$4"
    mutant_package "$m" "$2" "$3" "$D/pkg/fakeuapi_drv.omod" || { bad "mutant '$1' does not build"; tail -3 "$m.txt"; return; }
    runvm "m-$4" "$D/mutant.sh" "$m/pkg/lkpi-fakeuapi"
    has "m-$4" "lkpi: /dev/dri served by fakegc" || { bad "mutant '$1': the driver did not load"; return; }
    passes "m-$4" "$4" && bad "mutant '$1' passes $4" || ok "counter-proof: mutant '$1' turns $4 red"
}
if [ "${DRMF_MUTANTS:-1}" = 1 ]; then
    mutant "descriptors stay in the module" drmrt/files.c 's/^\t\treturn lkpi_user_fd_reserve(flags);/\t\t(void)flags;/' prime_fd_is_cloexec
    mutant "core buffers map without a handle" drmrt/file_ops.c 's/^\tif (!drm_vma_node_is_allowed(&obj->vma_node, file->private_data))/\tif (0)/' gem_mmap_core_without_handle_refused
    mutant "every page is the first one" drmrt/map_capture.c 's/^\tactive->pages\[.*\] = phys;/\tactive->pages[(addr - active->vma->vm_start) >> PAGE_SHIFT] = active->pages[0] ? active->pages[0] : phys;/' gem_mmap_scattered_pages
    mutant "ioctls wait in the driver" src/task.c 's/^\tcall_restartable = true;/\tcall_restartable = false;/' wait_leaves_files_usable
    mutant "the slept time is not taken off" drmrt/file_ops.c 's/^\tif (slept_ns \&\& hooks->restart_ioctl)/\tif (0)/' wait_relative_timeout
    mutant "every exported page is the first one" drmrt/shm_export.c 's/buffer->frames\[vma->vm_pgoff + i\]/buffer->frames[0]/' shm_export_scattered_pages
    mutant "module clock starts at zero" src/time.c 's/return elapsed + kernel_clock_base_ns;/return elapsed;/' syncobj_wait_deadline
fi
fin
