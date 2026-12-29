#!/usr/bin/env bash
. "$(dirname "${BASH_SOURCE[0]}")/../lib/brand-env.sh"
#
#   bash tools/install/oneshot.sh <name> <wie> "<skript>" [zeitlimit]
#
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh          # $QEMU_X86, $OSUM_QEMU_ACCEL
OUT=${OUT:-/tmp/install}
NAME=${1:-w}
WIE=${2:-iso}
SKRIPT=${3:-}
LIMIT=${4:-240}
MEM=${MEM:-512}

run_limited() {
    timeout "$LIMIT" "$@" > /dev/null 2>&1 &
    local pid=$!
    if [ -n "${STOP_ON:-}" ]; then
        while kill -0 "$pid" 2> /dev/null; do
            if grep -qa -- "$STOP_ON" "$OUT/$NAME.txt"; then
                sleep 1
                kill "$pid" 2> /dev/null
                break
            fi
            sleep 1
        done
    fi
    wait "$pid"
}

CRC=$(cat "$OUT/quelle.crc")
BASIS="osum vfs nokbd nosched noproc nofs noring3"

#     OTA_NETZ="nic nip=10.0.2.15/24 ngw=10.0.2.2 nsvc=0 nwait=0"
#
CPU=${OSUM_CPU:-max}
NETZ=${OTA_NETZ:-}
# $OSUM_RTC = QEMU's -rtc argument (e.g. "base=2026-10-11T11:00:00,clock=vm"):
# the hardware clock the guest finds at boot (r544 clock tests)
RTCARGS=()
[ -n "${OSUM_RTC:-}" ] && RTCARGS=(-rtc "$OSUM_RTC")
NETARGS=()
if [ -n "$NETZ" ]; then
    NETARGS=(-netdev "user,id=otan0"
             -device "${OTA_NIC:-e1000},netdev=otan0,mac=52:54:00:0a:0b:0c")
fi

while pgrep -f "file=$OUT/ziel.img" > /dev/null; do sleep 1; done

# A SECOND MEDIUM, if the caller asked for one. `ZWEITE_PLATTE` is the
# path of a raw image; it becomes the ATA slave, which the kernel calls
# /dev/hdb. This is how a run can back up onto something that is not the
# disk it is running from -- a backup on the same disk is not a backup.
ZWEITE=()
if [ -n "${ZWEITE_PLATTE:-}" ]; then
    ZWEITE=(-drive "file=$ZWEITE_PLATTE,format=raw,if=ide,index=1")
    # SECOND_DISK_LOG=<file>: record its writes and flushes, as DISK_WRITE_LOG does for the first disk
    if [ -n "${SECOND_DISK_LOG:-}" ]; then
        : > "$SECOND_DISK_LOG"
        ZWEITE=(-drive "if=ide,index=1,driver=blklogwrites,file.driver=file,file.filename=$ZWEITE_PLATTE,log.driver=file,log.filename=$SECOND_DISK_LOG")
    fi
fi

rm -f "$OUT/$NAME.txt"
: > "$OUT/$NAME.txt"

if [ "$WIE" = roh ]; then
    ROHDISK=(-drive "file=${OTA_DRIVE_PREFIX:-}$OUT/ziel.img,format=raw,if=ide,index=0")
    if [ "${OTA_DRIVE:-ide}" = ahci ]; then
        ROHDISK=(-device ich9-ahci,id=ahci0 -drive "if=none,id=hd0,file=${OTA_DRIVE_PREFIX:-}$OUT/ziel.img,format=raw${OTA_DRIVE_OPTS:-}"
                 -device ide-hd,drive=hd0,bus=ahci0.0)
    fi
    ZEILE="$BASIS"
    [ -n "${OSUM_EXTRA:-}" ] && ZEILE="$ZEILE $OSUM_EXTRA"
    [ -n "$NETZ" ] && ZEILE="$ZEILE $NETZ"
    [ -n "$SKRIPT" ] && ZEILE="$ZEILE script=$SKRIPT"
    run_limited $QEMU_X86 -machine pc -cpu "$CPU" -m "$MEM" -smp "${OSUM_SMP:-1}" \
        -kernel "$OUT/k.mb" -append "$ZEILE" \
        -serial "file:$OUT/$NAME.txt" -display none -no-reboot "${RTCARGS[@]}" \
        "${ROHDISK[@]}" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04
    rc=$?
elif [ "$WIE" = iso ]; then
    ISODISK=(-drive "file=${OTA_DRIVE_PREFIX:-}$OUT/ziel.img,format=raw,if=ide,index=0${OTA_DRIVE_OPTS:-}")
    if [ "${OTA_DRIVE:-ide}" = ahci ]; then
        ISODISK=(-device ich9-ahci,id=ahci0 -drive "if=none,id=hd0,file=${OTA_DRIVE_PREFIX:-}$OUT/ziel.img,format=raw${OTA_DRIVE_OPTS:-}"
                 -device ide-hd,drive=hd0,bus=ahci0.0)
    fi
    ZEILE="$BASIS modfs modcrc=$CRC"
    [ -n "${OSUM_EXTRA:-}" ] && ZEILE="$ZEILE $OSUM_EXTRA"
    [ -n "$NETZ" ] && ZEILE="$ZEILE $NETZ"
    [ -n "$SKRIPT" ] && ZEILE="$ZEILE script=$SKRIPT"
    run_limited $QEMU_X86 -machine pc -cpu "$CPU" -m "$MEM" -smp "${OSUM_SMP:-1}" \
        -kernel "$OUT/k.mb" -initrd "$OUT/quelle.img" -append "$ZEILE" \
        -serial "file:$OUT/$NAME.txt" -display none -no-reboot "${RTCARGS[@]}" \
        "${ISODISK[@]}" \
        "${ZWEITE[@]}" "${NETARGS[@]}" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04
    rc=$?
else
    {
        :
    }
    # ESP_KEEP=1: the caller already wrote /osboot.cfg on the ESP (tools/abkern)
    if [ -z "${ESP_KEEP:-}" ]; then
        ZL="osum vfs nokbd nosched noproc nofs noring3"
        [ -n "$NETZ" ] && ZL="$ZL $NETZ"
        # `initsh` is what runs the script on an image whose inittab has
        # no console target (every fUi image): without it init goes to
        # the graphical target and `script=` is never read.
        [ -n "$SKRIPT" ] && ZL="$ZL initsh script=$SKRIPT"
        printf 'timeout 0\n\nentry %s\nkernel /osum.mb\ncmdline %s\n' "$BRAND_PRODUCT" "$ZL" > "$OUT/$NAME.cfg"
        mcopy -o -i "$OUT/ziel.img@@1048576" "$OUT/$NAME.cfg" ::/osboot.cfg \
            || { echo "mcopy onto the EFI partition failed" >&2; exit 2; }
    fi
    OVMF=$(ls /usr/share/OVMF/OVMF_CODE.fd /usr/share/ovmf/OVMF.fd 2>/dev/null | head -1)
    VARS="$OUT/$NAME.vars.fd"
    cp -f /usr/share/OVMF/OVMF_VARS.fd "$VARS" 2>/dev/null || true
    if [ "${OTA_DRIVE:-ide}" = ahci ]; then
        DISKARGS=(-device ich9-ahci,id=ahci0 -drive "if=none,id=hd0,file=${OTA_DRIVE_PREFIX:-}$OUT/ziel.img,format=raw"
                  -device ide-hd,drive=hd0,bus=ahci0.0)
    else
        DISKARGS=(-drive "file=${OTA_DRIVE_PREFIX:-}$OUT/ziel.img,format=raw,if=ide,index=0")
    fi
    # DISK_WRITE_LOG=<file>: record every disk write (dm-log-writes format) for power-cut replays
    if [ -n "${DISK_WRITE_LOG:-}" ]; then
        : > "$DISK_WRITE_LOG"
        DISKARGS=(-device ich9-ahci,id=ahci0
                  -drive "if=none,id=hd0,driver=blklogwrites,file.driver=file,file.filename=$OUT/ziel.img,log.driver=file,log.filename=$DISK_WRITE_LOG"
                  -device ide-hd,drive=hd0,bus=ahci0.0)
    fi
    ARGS=(-machine pc -cpu "$CPU" -m "$MEM" -display none -no-reboot "${RTCARGS[@]}"
          -drive "if=pflash,format=raw,unit=0,readonly=on,file=$OVMF"
          -serial "file:$OUT/$NAME.txt"
          "${DISKARGS[@]}"
          "${ZWEITE[@]}" "${NETARGS[@]}"
          -device isa-debug-exit,iobase=0xf4,iosize=0x04)
    [ -f "$VARS" ] && ARGS+=(-drive "if=pflash,format=raw,unit=1,file=$VARS")
    # OSUM_QEMU_EXTRA: more QEMU arguments of the caller (space separated), e.g. a test device
    read -ra MORE <<< "${OSUM_QEMU_EXTRA:-}"
    ARGS+=("${MORE[@]}")
    run_limited $QEMU_X86 "${ARGS[@]}"
    rc=$?
fi
echo "$rc" > "$OUT/$NAME.rc"
echo "rc=$rc  $(wc -c < "$OUT/$NAME.txt") Oktette seriell"
exit 0
