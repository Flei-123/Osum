#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
firnenv_need_firnc1
ROOT=$(pwd)
D=$(mktemp -d)
XPID=""
trap '[ -n "$XPID" ] && kill "$XPID" 2>/dev/null; rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$*"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$*"; }
fin() { echo "VGT-GATE: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit $?; }
LDREAL=$(readlink -f /lib/ld-musl-x86_64.so.1 2>/dev/null || echo /usr/lib/x86_64-linux-musl/libc.so)
QEMU=${QEMU_X86:-qemu-system-x86_64}
KVM=(); [ -w /dev/kvm ] && KVM=(-accel kvm -cpu host)
SYSFS_CHECKS="sysfs_drm_dir_card sysfs_subsystem_pci_card sysfs_slot_name_card sysfs_ids_card sysfs_devname_card sysfs_config_card
    sysfs_drm_dir_render sysfs_subsystem_pci_render sysfs_slot_name_render sysfs_ids_render sysfs_devname_render sysfs_config_render
    sysfs_fstat_rdev_render sysfs_fstat_rdev_card sysfs_class_drm_list sysfs_class_dev_file sysfs_class_device_vendor"
VG_CHECKS="vg_open_render_node vg_open_card_node vg_version_name_render vg_getparam_3d_render vg_getparam_query_fix_render vg_getparam_unknown_render
    vg_get_caps vg_get_caps_unknown_set vg_resource_create vg_resource_info vg_map vg_wait vg_clear_red vg_clear_blue vg_exec_bad_handle
    vg_transfer_bad_handle vg_exec_empty_refused vg_exec_fence_out_signaled vg_exec_unknown_flag_refused vg_create_zero_size
    vg_version_name_card vg_getparam_3d_card vg_getparam_query_fix_card vg_getparam_unknown_card vg_resource_create_card_node
    vg_exec_dumb_handle_refused vg_transfer_dumb_refused vg_scanout_resource vg_clear_scan_blue vg_scanout_host_ahead vg_scanout_setcrtc
    vg_pattern_tight_resource vg_pattern_tight_upload vg_pattern_tight_setcrtc vg_pattern_tight_pixels_exact
    vg_pattern_padded_resource vg_pattern_padded_upload vg_pattern_padded_setcrtc vg_pattern_padded_pixels_exact
    vg_closed_fd_reaps_resources"

if [ -n "${KERNEL:-}" ]; then cp "$KERNEL" "$D/k.mb"; ok "kernel supplied"; else
    bash tools/build-kernel.sh "$D/k.mb" --stufe 0 > "$D/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.txt"; fin; }
fi
mkdir -p "$D/bin"
musl-gcc -static -O2 -o "$D/bin/t_virtgpu" tools/drm/t_virtgpu.c 2> "$D/cc.txt" && ok "test program builds" || { bad "test program"; head -5 "$D/cc.txt"; fin; }
. tools/unterbau/image.sh
build_image "$ROOT" "$D/img" && ok "image builds" || { bad "image"; fin; }

Xvfb -displayfd 3 -screen 0 800x600x24 -nolisten tcp 3>"$D/xdisplay" >/dev/null 2>&1 &
XPID=$!
i=0
while [ ! -s "$D/xdisplay" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i+1)); done
XD=":$(head -n1 "$D/xdisplay")"
[ "$XD" = ":" ] && { bad "Xvfb did not start"; fin; }

runvm() {
    local name=$1 kernel=$2 device=$3 display=$4 i=0 pid
    cp -f "$D/img/disk.img" "$D/$name.img"
    DISPLAY=$XD timeout 170 $QEMU "${KVM[@]}" -smp 1 -kernel "$kernel" -m 512 \
        -append "osum vfs gfx ${VGT_KARGS:-} nokbd nosched noproc nofs script=/bin/t_virtgpu;exit" -serial "file:$D/$name.ser" \
        -display "$display" -no-reboot $device -trace enable=virtio_gpu_cmd_res_xfer_fromh_3d -D "$D/$name.trace" -drive "file=$D/$name.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$D/$name.qemu" 2>&1 &
    pid=$!
    while [ $i -lt 640 ]; do
        grep -qa "VGT_DONE" "$D/$name.ser" 2>/dev/null && break
        kill -0 $pid 2>/dev/null || break
        sleep 0.25; i=$((i+1))
    done
    kill $pid 2>/dev/null; wait $pid 2>/dev/null
    rm -f "$D/$name.img"
}
scanout_pulls() {
    local res
    res=$(grep -a "^VGT_SCANOUT_RES " "$D/$1.ser" | tail -1 | awk '{print $2}')
    [ -n "$res" ] || { echo none; return; }
    grep -c "virtio_gpu_cmd_res_xfer_fromh_3d res $(printf '0x%x' "$res")\$" "$D/$1.trace"
}
verdict() { grep -a "^T t_virtgpu\.$2 " "$D/$1.ser" | tail -1; }

runvm new "$D/k.mb" "-vga none -device virtio-vga-gl" "gtk,gl=on"
for t in $SYSFS_CHECKS $VG_CHECKS; do
    line=$(verdict new "$t")
    case "$line" in *" PASS"*) ok "$t" ;; *) bad "$t: ${line:-no line}" ;; esac
done
pulls=$(scanout_pulls new)
[ "$pulls" != none ] && [ "$pulls" -ge 2 ] && ok "scan-out of a virgl object pulls the host pixels (host trace: $pulls TRANSFER_FROM_HOST for the resource)" || bad "scan-out pull missing (host trace count: $pulls)"
grep -qa "VGT_DONE" "$D/new.ser" && ok "test ran to the end" || bad "test did not finish"
grep -qa "EXCEPTION" "$D/new.ser" && bad "kernel exception" || ok "no kernel exception"

runvm flat "$D/k.mb" "-vga none -device virtio-vga" "none"
for t in vg_version_name_render vg_getparam_3d_render vg_resource_create vg_clear_red; do
    case "$(verdict flat "$t")" in *" PASS"*) bad "control without GL: $t passes" ;; *) ok "control without GL: $t does not pass" ;; esac
done

if [ -n "${KERNEL_OLD:-}" ]; then
    cp "$KERNEL_OLD" "$D/old.mb"
    runvm old "$D/old.mb" "-vga none -device virtio-vga-gl" "gtk,gl=on"
    red=0
    for t in sysfs_drm_dir_render sysfs_ids_render vg_version_name_render vg_getparam_3d_render vg_get_caps vg_clear_red; do
        case "$(verdict old "$t")" in *" PASS"*) ;; *) red=$((red+1)) ;; esac
    done
    [ "$red" -eq 6 ] && ok "counter-proof: old kernel fails sysfs, version name, getparam, get_caps, clear" || bad "counter-proof: old kernel passed $((6-red)) of 6 probes"
fi

if [ -n "${KERNEL_PREV:-}" ]; then
    cp "$KERNEL_PREV" "$D/prev.mb"
    runvm prev "$D/prev.mb" "-vga none -device virtio-vga-gl" "gtk,gl=on"
    prev_pulls=$(scanout_pulls prev)
    [ "$prev_pulls" = 1 ] && ok "counter-proof: kernel without the scan-out pull never pulls host pixels (host trace: $prev_pulls)" || bad "counter-proof: kernel without the scan-out pull pulls (host trace: $prev_pulls)"
    for t in vg_pattern_tight_pixels_exact vg_pattern_padded_pixels_exact; do
        case "$(verdict prev "$t")" in *" FAIL"*) ok "counter-proof: kernel without the pull shows wrong pixels for $t" ;; *) bad "counter-proof: kernel without the pull passes $t" ;; esac
    done
fi
fin
