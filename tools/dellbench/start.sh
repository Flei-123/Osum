#!/usr/bin/env bash
set -u
. "$(dirname "$0")/lib.sh"

GUEST=osum
PASSTHROUGH=()
DISPLAY_MODE=gtk
TIMEOUT_SECS=$WATCHDOG_SECS
HEADLESS_OK=0
RELEASE_ON_HANG=1
EXTRA_ARGS=()

usage() {
    echo "usage: start.sh [--guest osum|ubuntu] [--xhci] [--hda] [--display gtk|none] [--timeout SECS]"
    echo "                [--headless-ok] [--ps2] [--keep-disk] [-- extra qemu args]"
    exit 2
}

while [ $# -gt 0 ]; do
    case $1 in
        --guest) GUEST=$2; shift ;;
        --xhci) PASSTHROUGH+=("$XHCI_BDF") ;;
        --hda) PASSTHROUGH+=("$HDA_BDF") ;;
        --display) DISPLAY_MODE=$2; shift ;;
        --timeout) TIMEOUT_SECS=$2; shift ;;
        --headless-ok) HEADLESS_OK=1 ;;
        --ps2) PS2=on ;;
        --keep-disk) KEEP_DISK=1 ;;
        --no-hang-release) RELEASE_ON_HANG=0 ;;
        --) shift; EXTRA_ARGS=("$@"); break ;;
        *) usage ;;
    esac
    shift
done
PS2=${PS2:-off}
KEEP_DISK=${KEEP_DISK:-0}

check_preconditions() {
    vm_active && die "VM already running (stop.sh first)"
    [ -r "$OVMF_CODE" ] || die "OVMF missing"
    if [ ${#PASSTHROUGH[@]} -gt 0 ] && [ "$DISPLAY_MODE" != gtk ] && [ "$HEADLESS_OK" != 1 ]; then
        die "passthrough needs the gtk window so the Boss sees the guest (or --headless-ok)"
    fi
    if [ "$DISPLAY_MODE" = gtk ]; then
        desktop_ready || die "no desktop session of $DESKTOP_USER (wayland socket missing)"
    fi
}

prepare_run_dir() {
    mkdir -p "$RUN_DIR" "$LOG_DIR"
    [ -s "$SERIAL_LOG" ] && mv -f "$SERIAL_LOG" "$LOG_DIR/serial-$(date +%Y%m%d-%H%M%S).log"
    : > "$SERIAL_LOG"
    rm -f "$RUN_DIR"/*.sock
    cp -f "$OVMF_VARS_TEMPLATE" "$RUN_DIR/ovmf_vars.fd"
    echo "$GUEST" > "$RUN_DIR/guest"
}

prepare_osum_disks() {
    [ -e "$IMAGE_DIR/current.img" ] || die "no image selected (swap.sh <image> first)"
    cp -f --reflink=auto "$IMAGE_DIR/current.img" "$RUN_DIR/guest.img"
    if [ "$KEEP_DISK" != 1 ] || [ ! -e "$BENCH_DIR/disk.qcow2" ]; then
        qemu-img create -q -f qcow2 "$BENCH_DIR/disk.qcow2" 16G
    fi
    DRIVES=(-drive if=none,id=main,format=raw,file="$RUN_DIR/guest.img"
            -device ide-hd,drive=main,bus=ide.0,bootindex=1
            -drive if=none,id=data,format=qcow2,file="$BENCH_DIR/disk.qcow2"
            -device ide-hd,drive=data,bus=ide.1)
}

prepare_ubuntu_disks() {
    [ -e "$IMAGE_DIR/ubuntu-cloud.img" ] || die "ubuntu cloud image missing"
    [ -e "$IMAGE_DIR/seed.iso" ] || "$BENCH_DIR/ubuntu-seed.sh" || die "seed build failed"
    rm -f "$RUN_DIR/ubuntu.qcow2"
    qemu-img create -q -f qcow2 -b "$IMAGE_DIR/ubuntu-cloud.img" -F qcow2 "$RUN_DIR/ubuntu.qcow2" 16G
    DRIVES=(-drive if=none,id=main,format=qcow2,file="$RUN_DIR/ubuntu.qcow2"
            -device ide-hd,drive=main,bus=ide.0,bootindex=1
            -drive if=none,id=seed,format=raw,readonly=on,file="$IMAGE_DIR/seed.iso"
            -device ide-cd,drive=seed,bus=ide.1)
}

build_qemu_args() {
    local display_args=(-display none)
    [ "$DISPLAY_MODE" = gtk ] && display_args=(-display gtk,zoom-to-fit=off)
    QEMU_ARGS=(qemu-system-x86_64 -name osumbench,debug-threads=on -machine "q35,accel=kvm,i8042=$PS2" -cpu host
        -smp "$VM_CPUS" -m "$VM_RAM_MB" -no-reboot
        -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE"
        -drive if=pflash,format=raw,file="$RUN_DIR/ovmf_vars.fd"
        "${DRIVES[@]}"
        -netdev user,id=n0 -device e1000e,netdev=n0
        -device VGA "${display_args[@]}"
        -serial file:"$SERIAL_LOG"
        -monitor unix:"$RUN_DIR/mon.sock",server,nowait
        -qmp unix:"$RUN_DIR/qmp.sock",server,nowait)
    if [ ${#PASSTHROUGH[@]} -eq 0 ]; then
        QEMU_ARGS+=(-device qemu-xhci,id=vxhci -device usb-kbd,bus=vxhci.0 -device usb-mouse,bus=vxhci.0)
    fi
    local bdf
    for bdf in "${PASSTHROUGH[@]}"; do QEMU_ARGS+=(-device "vfio-pci,host=$bdf"); done
    QEMU_ARGS+=("${EXTRA_ARGS[@]}")
}

start_watchdog() {
    systemctl reset-failed "$WATCHDOG_UNIT" 2>/dev/null
    systemd-run -q --unit="$WATCHDOG_UNIT" --collect "$BENCH_DIR/watchdog.sh" "$TIMEOUT_SECS" "$RELEASE_ON_HANG" \
        || die "watchdog did not start"
}

start_vm() {
    local uid; uid=$(desktop_uid)
    systemctl reset-failed "$VM_UNIT" 2>/dev/null
    printf '%s\n' "${PASSTHROUGH[*]:-}" > "$RUN_DIR/passthrough"
    systemd-run -q --unit="$VM_UNIT" --collect \
        -p ExecStopPost="$BENCH_DIR/release.sh" -p TimeoutStopSec=30 \
        -E XDG_RUNTIME_DIR="/run/user/$uid" -E WAYLAND_DISPLAY=wayland-0 -E GDK_BACKEND=wayland \
        "${QEMU_ARGS[@]}"
}

check_preconditions
prepare_run_dir
if [ "$GUEST" = ubuntu ]; then prepare_ubuntu_disks; else prepare_osum_disks; fi
build_qemu_args
echo "$(now_epoch)" > "$RUN_DIR/started"
if [ ${#PASSTHROUGH[@]} -gt 0 ]; then
    start_watchdog
    for bdf in "${PASSTHROUGH[@]}"; do "$BENCH_DIR/vfio.sh" bind "$bdf" || { "$BENCH_DIR/release.sh"; die "bind failed"; }; done
fi
if ! start_vm; then
    "$BENCH_DIR/release.sh"
    die "VM did not start"
fi
log "VM started: guest=$GUEST display=$DISPLAY_MODE passthrough='${PASSTHROUGH[*]:-}' timeout=${TIMEOUT_SECS}s serial=$SERIAL_LOG"
