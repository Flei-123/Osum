#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# QEMU helpers of tools/rootmove/run.sh: boot the installed disk, cut the power, type at the prompt.
. tools/lib/pidkill.sh
BASIS="osum vfs nosched noproc nofs noring3"

# boot <name> <extra words> [extra qemu args...]: starts QEMU in the background, serial to $T/<name>.txt
boot() {
    local name=$1 words=$2
    shift 2
    : > "$T/$name.txt"
    timeout "${BOOT_LIMIT:-600}" $QEMU_X86 -m 768 -kernel "$T/build/k.mb" -append "$BASIS $words" \
        -serial "file:$T/$name.txt" -display none -no-reboot \
        -device ich9-ahci,id=ahci0 -drive "if=none,id=hd0,file=$DISK,format=raw" -device ide-hd,drive=hd0,bus=ahci0.0 \
        -monitor "unix:$T/$name.sock,server,nowait" -device isa-debug-exit,iobase=0xf4,iosize=0x04 "$@" \
        > "$T/$name.qemu" 2>&1 &
    QPID=$!
}

# wait_line <name> <regex> [seconds]: true when the line appears while the guest runs
wait_line() {
    local i=0
    while [ $i -lt $(( ${3:-400} * 5 )) ]; do
        grep -aqE -- "$2" "$T/$1.txt" && return 0
        kill -0 "$QPID" 2>/dev/null || break
        sleep 0.2
        i=$((i + 1))
    done
    grep -aqE -- "$2" "$T/$1.txt"
}

# The host's page cache keeps what QEMU wrote; killing it is the guest's power cut.
power_off() {
    # QPID is the timeout wrapper; QEMU is its child.
    osum_kill_tree "$QPID" KILL
    wait "$QPID" 2>/dev/null
}

finish_guest() {
    wait "$QPID" 2>/dev/null
}

# type_keys <name> <key>...: QEMU key names, one monitor command each
type_keys() {
    local name=$1
    shift
    python3 -I - "$T/$name.sock" "$@" <<'PY'
import socket, sys, time
s = socket.socket(socket.AF_UNIX)
s.connect(sys.argv[1])
time.sleep(0.3)
for key in sys.argv[2:]:
    s.sendall(("sendkey %s\n" % key).encode())
    time.sleep(0.15)
time.sleep(0.5)
PY
}

# keys_of <text> <layout>: key names that produce <text> (letters, digits, '-') on us or de
keys_of() {
    local text=$1 layout=$2 i c
    for ((i = 0; i < ${#text}; i++)); do
        c=${text:i:1}
        if [ "$c" = - ]; then
            if [ "$layout" = de ]; then c=slash; else c=minus; fi
        elif [ "$layout" = de ] && [ "$c" = z ]; then c=y
        elif [ "$layout" = de ] && [ "$c" = y ]; then c=z
        fi
        printf '%s ' "$c"
    done
}
