#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/fsstall/run.sh -- the system must stay responsive while files are written.
#
# Four cores, a throttled AHCI disk, several processes writing and fsyncing
# large files. Meanwhile a heartbeat that never touches the file system, a
# directory listing and an exec are timed and counted (kernel/user/fsstall.fi).
# Afterwards the same load is killed hard: the remounted file system has to be
# consistent and every file reported as flushed has to be there.
#
# usage: bash tools/fsstall/run.sh        (run it through /root/jarvis/bin/heavy)
#        KERNEL=<k.mb> measures an already built kernel; SECS, WRITERS, IOPS,
#        BPS, CACHE shape the load; LIMIT_*_MS are the latency bounds, MIN_*_OPS
#        the probe rounds expected in SECS; CRASHES is the number of kills.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
. tools/lib/qemu.sh
. tools/lib/summary.sh; summary_begin FSSTALL
export FIRNLIB="$PWD/lib"
SECS=${SECS:-20}
CORES=4
WRITERS=${WRITERS:-3}
FILE_MIB=${FILE_MIB:-8}
IOPS=${IOPS:-200}
BPS=${BPS:-4194304}
# A guest flush becomes a host fsync with the default cache, so the latencies
# would measure the host disk instead of the kernel.
CACHE=${CACHE:-unsafe}
CRASHES=${CRASHES:-3}
# Without the bulk lock every core ends up spinning on the fs lock: ls and exec
# then take 2.6 to 15 s. With it they stay below 1.7 s on a loaded host.
LIMIT_BEAT_MS=${LIMIT_BEAT_MS:-2000}
LIMIT_LS_MS=${LIMIT_LS_MS:-2500}
LIMIT_EXEC_MS=${LIMIT_EXEC_MS:-2500}
LIMIT_WRITE_MS=${LIMIT_WRITE_MS:-3000}
# How often the probes came round is the clearest sign of a mute system. In 20 s
# the spinning kernel managed about 60 beats and 10 ls/exec, the sleeping one
# more than 1200 and 50.
MIN_BEAT_OPS=${MIN_BEAT_OPS:-$((SECS * 20))}
MIN_LS_OPS=${MIN_LS_OPS:-$((SECS * 5 / 4))}
MIN_EXEC_OPS=${MIN_EXEC_OPS:-$((SECS * 5 / 4))}
D=$(mktemp -d)
trap 'summary_guard; rm -rf "$D"; summary_exit_status || exit 1' EXIT
trap 'exit 1' HUP INT TERM

if [ -n "${KERNEL:-}" ]; then
    cp "$KERNEL" "$D/k.mb"
else
    bash tools/build-kernel.sh "$D/k.mb" --stufe 0 > "$D/k.log" 2>&1 || { echo "FSSTALL: kernel build failed"; tail -8 "$D/k.log"; exit 1; }
fi
as --64 -o "$D/crt.o" kernel/user/crt.s
for p in sh cat fsstall; do
    "$FIRNC" "kernel/user/$p.fi" -o "$D/$p.o" && ld -T kernel/user/user.ld \
        --defsym=USER_ENTRY=_F0.u_start -o "$D/$p.elf" "$D/crt.o" "$D/$p.o" \
        || { echo "FSSTALL: building $p failed"; exit 1; }
done
mkdir -p "$D/etc"
SPECS=()
for i in $(seq 1 100); do
    echo "entry $i" > "$D/etc/f$i.conf"
    SPECS+=("/etc/f$i.conf=$D/etc/f$i.conf")
done
bash tools/mkfsfi/mkfs.sh build "$D/root.img" 524288 --v3 --inodes=1024 --journal /bin/ /etc/ /load/ /proc/ \
    "/bin/sh=$D/sh.elf" "/bin/cat=$D/cat.elf" "/bin/fsstall=$D/fsstall.elf" "${SPECS[@]}" \
    > "$D/mkfs.log" 2>&1 || { echo "FSSTALL: mkfs failed"; tail -5 "$D/mkfs.log"; exit 1; }
cp --sparse=always "$D/root.img" "$D/pristine.img"

# qemu_args <image> <serial-log> <drive-options> <script>
# Without smpfrueh the boot script runs before the other cores start, and the
# whole load would be measured on one core.
qemu_args() {
    QEMU_ARGS=(-machine q35 -cpu max -m 512 -smp "$CORES" -kernel "$D/k.mb"
        -append "osum vfs nokbd nosched noproc nofs noring3 smpfrueh script=$4"
        -display none -no-reboot -serial "file:$2"
        -drive "file=$1,format=raw,if=none,id=d0$3"
        -device ahci,id=a0 -device ide-hd,drive=d0,bus=a0.0
        -device isa-debug-exit,iobase=0xf4,iosize=0x04)
}

qemu_args "$D/root.img" "$D/serial.txt" ",cache=$CACHE,throttling.iops-total=$IOPS,throttling.bps-total=$BPS" \
    "fsstall run $SECS $WRITERS $FILE_MIB;cat /proc/vfscache;exit"
timeout $((SECS * 4 + 180)) $QEMU_X86 "${QEMU_ARGS[@]}" > /dev/null 2>&1
sed -e 's/\x1b\[[0-9;=]*[a-zA-Z]//g' -e 's/\r//g' "$D/serial.txt" > "$D/serial.clean"
grep -a "^fsstall:\|^fslock\." "$D/serial.clean"
[ -n "${KEEP_LOG:-}" ] && cp "$D/serial.clean" "$KEEP_LOG"

pass=0
fail=0
ok() { echo "  ok   $1"; pass=$((pass + 1)); }
bad() { echo "  FAIL $1"; fail=$((fail + 1)); }
# Worst latency of one role; the writers report one line each.
bounded() {
    local worst
    worst=$(grep -a "^fsstall: $1 max_ms=" "$D/serial.clean" | sed 's/.*max_ms=\([0-9]*\).*/\1/' | sort -n | tail -1)
    if [ -n "$worst" ] && [ "$worst" -le "$2" ]; then
        ok "$1 is bounded by $2 ms"
    else
        bad "$1 took ${worst:-no result} ms, limit $2 ms"
    fi
}

# Probe rounds of one role.
rounds_at_least() {
    local got
    got=$(grep -a "^fsstall: $1 max_ms=" "$D/serial.clean" | sed 's/.*ops=\([0-9]*\).*/\1/' | head -1)
    if [ -n "$got" ] && [ "$got" -ge "$2" ]; then
        ok "$1 came round $got times (at least $2)"
    else
        bad "$1 came round ${got:-no} times, at least $2 expected"
    fi
}

# Returns as soon as one more file is reported. A kill right then leaves a flush
# that only claimed to be done no time to catch up.
kill_after_next_report() {
    local seen
    seen=$(grep -ac "fsstall: kept" "$1")
    for _ in $(seq 1 500); do
        [ "$(grep -ac "fsstall: kept" "$1")" -gt "$seen" ] && return
        kill -0 "$2" 2>/dev/null || return
        sleep 0.01
    done
}

# SIGKILL in the middle of the load, mount again (journal replay) and let the
# host check structure and flushed files. cache=directsync, or the host page
# cache would survive the kill and nothing would be tested.
crash_once() {
    local img="$D/crash-$1.img" log="$D/crash-$1.txt" pid
    cp --sparse=always "$D/pristine.img" "$img"
    qemu_args "$img" "$log" ",cache=directsync" "fsstall run 120 $WRITERS $FILE_MIB keep;exit"
    $QEMU_X86 "${QEMU_ARGS[@]}" > /dev/null 2>&1 &
    pid=$!
    for _ in $(seq 1 600); do
        grep -qa "fsstall: load started" "$log" 2>/dev/null && break
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.1
    done
    sleep "$((1 + RANDOM % 5)).$((RANDOM % 10))"
    kill_after_next_report "$log" "$pid"
    kill -9 "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    qemu_args "$img" "$log.remount" ",cache=directsync" "exit"
    timeout 300 $QEMU_X86 "${QEMU_ARGS[@]}" > /dev/null 2>&1
    if grep -qa "fsstall: load started" "$log" && grep -qa "osum: mount=1" "$log.remount" \
        && python3 tools/fsrobust/check.py struktur "$img" > "$log.check" 2>&1 \
        && python3 -I tools/fsstall/durable.py "$img" "$log" >> "$log.check" 2>&1; then
        ok "crash $1 under load: consistent, $(grep -a "^durable:" "$log.check")"
    else
        local why
        why=$(grep -a "BEFUND\|INFO\|durable:\|LOST" "$log.check" 2>/dev/null | head -3 | tr '\n' ' ')
        grep -qa "fsstall: load started" "$log" || why="the load never started"
        [ -n "$why" ] || { grep -qa "osum: mount=1" "$log.remount" || why="remount failed: $(tail -n 3 "$log.remount" | tr '\n' ' ')"; }
        bad "crash $1 under load: $why"
    fi
}

if grep -qa "^fsstall: done" "$D/serial.clean" && ! grep -qa "^fsstall: .* failed" "$D/serial.clean"; then
    ok "load and probes ran to the end"
else
    bad "load or probes did not finish"
fi
if grep -qa "lock: stuck\|panic" "$D/serial.clean"; then bad "kernel reports a stuck lock or panic"; else ok "no stuck lock, no panic"; fi
line_of() { grep -an -m1 "$1" "$D/serial.clean" | cut -d: -f1; }
online=$(line_of "smp: frueh online=$CORES of $CORES")
started=$(line_of "fsstall: load started")
if [ -n "$online" ] && [ -n "$started" ] && [ "$online" -lt "$started" ]; then
    ok "the load ran after all $CORES cores were online"
else
    bad "the load did not run on $CORES cores (online line ${online:-none}, load line ${started:-none})"
fi
bounded heartbeat "$LIMIT_BEAT_MS"
bounded ls "$LIMIT_LS_MS"
bounded exec "$LIMIT_EXEC_MS"
bounded write "$LIMIT_WRITE_MS"
rounds_at_least heartbeat "$MIN_BEAT_OPS"
rounds_at_least ls "$MIN_LS_OPS"
rounds_at_least exec "$MIN_EXEC_OPS"
for n in $(seq 1 "$CRASHES"); do crash_once "$n"; done
summary_emit "$pass" "$fail" $((10 + CRASHES))
