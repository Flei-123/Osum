#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# libcard.sh -- boots Osum in QEMU with the model of an Intel 8265 and its access point (kernel/drv/net/wlan/testbed).
# Sourced by the gates that run the native Wi-Fi driver; the caller stands in the root of the tree.
#
#   card_setup <NAME> <program>...               temp dir $T, programs, firmware file, kernel $T/k.img; ends the gate
#                                                when something does not build
#   card_kernel <out.img> [<firn library>]       one more kernel, for example with a mutated library
#   card_wait <count> <seconds>                  prints the shell lines that wait in small steps
#   card_image <name> <script> [<path>=<file>...]  disk with the programs and the shell script that runs after the boot
#   card_run <name> "<kernel words>" [<QEMU argument>...]  boots the disk, readable log: $T/<name>.klar
#   card_done                                    result line, status 1 after a failed check
#   ok bad has hasnot count_ge field section     checks on a log
#
# $T/good.conf and $T/wrong.conf hold the model network with the right and with a wrong password.
# CARD_KEEP=<dir> keeps the logs; CARD_TIMEOUT (seconds), CARD_BLOCKS (disk size), CARD_KERNEL change one call.

CARD_FIRMWARE=/lib/firmware/intel/iwlwifi/iwlwifi-8265-36.ucode
CARD_NO_NIC="-nic none"
CARD_E1000="-netdev user,id=n0,net=10.0.2.0/24 -device e1000,netdev=n0"
pass=0; fail=0

ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' present" || ok "$3"; }
count_ge() { local c; c=$(grep -ac -- "$2" "$1"); [ "$c" -ge "$3" ] && ok "$4 ($c)" || bad "$4 -- '$2' seen $c times, want >= $3"; }
field() { grep -aoE "$2=[0-9]+" "$1" | tail -1 | cut -d= -f2; }
# The lines between the marks ==FROM== and ==TO== that the shell script prints.
section() { awk -v a="==$2==" -v b="==$3==" '$0 ~ a {f=1; next} $0 ~ b {f=0} f' "$1"; }

card_done() {
    echo "$CARD_NAME: $pass ok, $fail fail"
    [ "$fail" -eq 0 ]
}

card_abort() { bad "$1"; card_done; exit 1; }

card_cleanup() {
    if [ -n "${CARD_KEEP:-}" ]; then mkdir -p "$CARD_KEEP"; cp "$T"/*.klar "$CARD_KEEP"/ 2>/dev/null; fi
    rm -rf "$T"
}

card_kernel() {
    KERNEL_FIRNLIB=${2:-} ./tools/build-kernel.sh "$1" --stufe 0 --testbed > "$1.txt" 2>&1 && return 0
    tail -30 "$1.txt"
    return 1
}

card_programs() {
    CARD_PROGRAMS+=("$@")
    bash tools/sync/build.sh "$T/bin" 0 "$@" > "$T/programs.txt" 2>&1 && return 0
    tail "$T/programs.txt"
    return 1
}

card_setup() {
    CARD_NAME=$1; shift
    command -v qemu-system-x86_64 >/dev/null || { echo "$CARD_NAME: skipped, no qemu"; exit 0; }
    CARD_ACCEL=tcg; [ -w /dev/kvm ] && CARD_ACCEL=kvm
    CARD_PROGRAMS=()
    export FIRNLIB="$PWD/lib"
    . tools/lib/firnenv.sh
    T=$(mktemp -d); trap card_cleanup EXIT
    mkdir -p "$T/blobs" "$T/bin"
    python3 -I tools/iwlfh/ref.py gen "$T/blobs" || card_abort "reference generator"
    card_programs "$@" && ok "programs build" || card_abort "programs build"
    card_kernel "$T/k.img" && ok "kernel builds" || card_abort "kernel builds"
    printf 'ssid OrientFake\npsk orient-fake-pw1\n' > "$T/good.conf"
    printf 'ssid OrientFake\npsk wrong-password-9\n' > "$T/wrong.conf"
}

card_wait() { local i; for ((i=0; i<$1; i++)); do echo "sleep $2"; done; }

card_image() {
    local name=$1 script=$2 program files=(); shift 2
    for program in "${CARD_PROGRAMS[@]}"; do files+=("/bin/$program=$T/bin/$program.elf"); done
    bash tools/mkfsfi/mkfs.sh build "$T/$name.img" "${CARD_BLOCKS:-20000}" --v3 /bin/ /t/ /etc/ /proc/ /lib/ /lib/firmware/ \
        /lib/firmware/intel/ /lib/firmware/intel/iwlwifi/ "${files[@]}" "/t/s.sh=$script" "$CARD_FIRMWARE=$T/blobs/v7.bin" "$@" \
        > "$T/$name.mkfs" 2>&1 && return 0
    tail -3 "$T/$name.mkfs"
    card_abort "image $name"
}

card_run() {
    local name=$1 words=$2; shift 2
    [ $# -gt 0 ] || set -- $CARD_NO_NIC
    timeout "${CARD_TIMEOUT:-400}" qemu-system-x86_64 -accel "$CARD_ACCEL" -smp 1 -kernel "${CARD_KERNEL:-$T/k.img}" -m 512 \
        -append "osum vfs $words script=sh /t/s.sh;exit" \
        -serial "file:$T/$name.txt" -display none -no-reboot "$@" \
        -drive "file=$T/$name.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    tr -cd '\11\12\15\40-\176' < "$T/$name.txt" > "$T/$name.klar"
}
