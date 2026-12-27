#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/../.."
WD=${WD:-/root/fxhp}
SHORT_STALL_S=${SHORT_STALL_S:-15}
LONG_STALL_S=${LONG_STALL_S:-40}
STALL_BPS=${STALL_BPS:-1}
TMO=${TMO:-200}
RESTART_LINE="ahci: command failed, restarting port"
if [ -n "${KEEP:-}" ]; then D=$(mktemp -d /var/tmp/ahcirecover.XXXXXX); else D=$(mktemp -d); fi
[ -n "${KEEP:-}" ] || trap 'rm -rf "$D"' EXIT
[ -z "${KEEP:-}" ] || echo "AHCIRECOVER: keeping $D"
pass=0
fail=0
ok() { pass=$((pass + 1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$1"; }

stalled_boot() {
    local kernel=$1 out=$2 stall_s=$3
    mkdir -p "$out"
    KERNEL=$kernel DRIVE=ahci SPEC=$WD/fxrun/spec.txt BLOCKS=1000000 TMO=$TMO \
        bash tools/linuxapps/run.sh "$WD" tools/ahcirecover/guest.sh "$out" > "$out.log" 2>&1 &
    local runner=$!
    while [ ! -S "$out/mon.sock" ]; do sleep 0.2; done
    while ! grep -qa "mb:" "$out/ser.txt" 2>/dev/null; do sleep 0.1; done
    printf 'block_set_io_throttle d0 %s 0 0 0 0 0\n' "$STALL_BPS" | socat -t10 - "UNIX-CONNECT:$out/mon.sock" > /dev/null
    sleep "$stall_s"
    printf 'block_set_io_throttle d0 0 0 0 0 0 0\n' | socat -t10 - "UNIX-CONNECT:$out/mon.sock" > /dev/null
    wait "$runner"
}

restarted() {
    local out=$1
    local text
    text=$(cat "$out/ser.clean" 2>/dev/null)
    case "$text" in *"$RESTART_LINE"*) return 0 ;; esac
    return 1
}

reached_end() {
    local out=$1
    local text
    text=$(cat "$out/ser.clean" 2>/dev/null)
    case "$text" in *FX-END*) return 0 ;; esac
    return 1
}

if [ -n "${KERNEL:-}" ]; then
    KMB=$KERNEL
else
    KMB=$D/k.img
    bash tools/build-kernel.sh "$KMB" --stufe 0 > "$D/k.log" 2>&1 || { echo "AHCIRECOVER: kernel build failed"; tail -8 "$D/k.log"; exit 1; }
fi

stalled_boot "$KMB" "$D/short" "$SHORT_STALL_S"
if reached_end "$D/short"; then ok "boot completes after a ${SHORT_STALL_S} s disk stall"; else bad "boot did not complete after a ${SHORT_STALL_S} s disk stall"; fi
if restarted "$D/short"; then bad "a ${SHORT_STALL_S} s stall (below the 30 s command timeout) restarted the port"; else ok "a ${SHORT_STALL_S} s stall does not restart the port"; fi

stalled_boot "$KMB" "$D/long" "$LONG_STALL_S"
if restarted "$D/long"; then ok "counter-probe: a ${LONG_STALL_S} s stall is detected as a failed command"; else bad "counter-probe: a ${LONG_STALL_S} s stall left no restart line"; fi

if [ -n "${OLDK:-}" ]; then
    stalled_boot "$OLDK" "$D/old" "$SHORT_STALL_S"
    if restarted "$D/old"; then ok "counter-probe: old kernel restarts the port after ${SHORT_STALL_S} s"; else bad "counter-probe: old kernel did not restart the port after ${SHORT_STALL_S} s"; fi
fi
echo "AHCIRECOVER: $pass ok, $fail failed"
[ "$fail" -eq 0 ]
