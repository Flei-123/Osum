#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate: generic GPU core on refgpu (BO placement, VM_BIND, queue, submit, fence, dma-buf, fd teardown).
# Env: KERNEL=<prebuilt .mb>, KERNEL_OLD=<main kernel without the core>, GC_MUTANTS=1 (build 3 mutant kernels).
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
firnenv_need_firnc1
. tools/lib/mutant.sh
. tools/lib/qemu.sh
. tools/lib/summary.sh; summary_begin GPUCORE-GATE
ROOT=$(pwd)
D=$(mktemp -d)
TREES=()
cleanup() { for t in "${TREES[@]}"; do git worktree remove --force "$t" > /dev/null 2>&1; done; rm -rf "$D"; summary_guard; }
trap cleanup EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$*"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$*"; }
fin() { summary_emit "$pass" "$fail"; exit $?; }
CPU=(); [ "$OSUM_QEMU_ACCEL" = kvm ] && CPU=(-cpu host)
LDREAL=$(readlink -f /lib/ld-musl-x86_64.so.1 2>/dev/null || echo /usr/lib/x86_64-linux-musl/libc.so)
# image.sh brings its own build_kernel (level 1); source it first so the level-0 builder below wins.
. tools/unterbau/image.sh
CHECKS="gc_open_render gc_device_query gc_setup gc_queue_create gc_bo_bad_placement_refused gc_bind_wrong_handle_refused
    gc_bind_wrong_vm_refused gc_bind_overlap_refused gc_queue_wrong_vm_refused gc_queue_bad_class_refused gc_exec_runs_commands
    gc_exec_wrong_queue_refused gc_exec_wrong_signal_refused gc_exec_wrong_wait_refused gc_exec_waits_for_dependency
    gc_unbound_va_faults gc_guilty_queue_refuses_exec gc_fence_wait_times_out gc_hung_job_reset_by_scheduler
    gc_unbind_removes_mapping gc_unbind_twice_refused gc_dmabuf_shared_between_clients gc_closed_fd_reaps_everything
    gc_vm_destroy_busy_refused gc_queue_destroy gc_queue_destroy_twice_refused"

build_kernel() {
    local tree=$1 out=$2
    (cd "$tree" && bash tools/build-kernel.sh "$out" --stufe 0) > "$out.txt" 2>&1
}

if [ -n "${KERNEL:-}" ]; then cp "$KERNEL" "$D/k.mb"; ok "kernel supplied"; else
    build_kernel "$ROOT" "$D/k.mb" && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.mb.txt"; fin; }
fi
mkdir -p "$D/bin"
musl-gcc -static -O2 -o "$D/bin/t_gpucore" tools/drm/t_gpucore.c 2> "$D/cc.txt" && ok "test program builds" || { bad "test program"; head -5 "$D/cc.txt"; fin; }
build_image "$ROOT" "$D/img" && ok "image builds" || { bad "image"; fin; }

runvm() {
    local name=$1 kernel=$2 words=$3 i=0 pid
    cp -f "$D/img/disk.img" "$D/$name.img"
    timeout 120 $QEMU_X86 "${CPU[@]}" -smp 1 -kernel "$kernel" -m 512 -vga std -display none \
        -append "osum vfs gfx $words nokbd nosched noproc nofs script=/bin/t_gpucore;exit" -serial "file:$D/$name.ser" \
        -no-reboot -drive "file=$D/$name.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$D/$name.qemu" 2>&1 &
    pid=$!
    while [ $i -lt 400 ]; do
        grep -qa "GCT_DONE" "$D/$name.ser" 2>/dev/null && break
        kill -0 $pid 2>/dev/null || break
        sleep 0.25; i=$((i+1))
    done
    kill $pid 2>/dev/null; wait $pid 2>/dev/null
    rm -f "$D/$name.img"
}
verdict() { grep -a "^T t_gpucore\.$2 " "$D/$1.ser" | tail -1; }
passes() { case "$(verdict "$1" "$2")" in *" PASS"*) return 0 ;; *) return 1 ;; esac; }

runvm new "$D/k.mb" refgpu
for t in $CHECKS; do
    passes new "$t" && ok "$t" || bad "$t: $(verdict new "$t" || true)"
done
grep -qa "GCT_DONE" "$D/new.ser" && ok "test ran to the end" || bad "test did not finish"
grep -qa "EXCEPTION" "$D/new.ser" && bad "kernel exception" || ok "no kernel exception"

runvm noword "$D/k.mb" ""
passes noword gc_device_query && bad "counter-proof: core answers without the refgpu word" || ok "counter-proof: without the refgpu word the core reports no device ($(verdict noword gc_device_query | cut -c1-60))"

if [ -n "${KERNEL_OLD:-}" ]; then
    cp "$KERNEL_OLD" "$D/old.mb"
    runvm old "$D/old.mb" refgpu
    passes old gc_device_query || passes old gc_exec_runs_commands && bad "counter-proof: old kernel passes" || ok "counter-proof: old kernel has no generic core"
fi

# Mutant kernels: each removes one guarantee and must turn exactly its check red.
mutant_run() {
    local name=$1 file=$2 fn=$3 stmt=$4 check=$5 tree="$D/tree-$1"
    mutant_tree "$tree" "$file" "$fn" "$stmt" || { bad "mutant $name: tree"; return; }
    TREES+=("$tree")
    build_kernel "$tree" "$D/$name.mb" || { bad "mutant $name: build"; return; }
    runvm "$name" "$D/$name.mb" refgpu
    passes "$name" "$check" && bad "mutant $name: $check still passes" || ok "mutant $name: $check red"
}
if [ "${GC_MUTANTS:-0}" = 1 ]; then
    mutant_run noreap kernel/gfx/drm/gpucore/gcioctl.fi client_gone "return" gc_closed_fd_reaps_everything
    mutant_run notimeout kernel/gfx/drm/gpucore/gcsched.fi check_timeout "return" gc_hung_job_reset_by_scheduler
    mutant_run anyqueue kernel/gfx/drm/gpucore/gcqueue.fi lookup "return 0" gc_exec_wrong_queue_refused
fi
fin
