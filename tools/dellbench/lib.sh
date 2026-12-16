. "$(dirname "${BASH_SOURCE[0]}")/conf.sh"

log() { printf '%s %s\n' "$(date +%H:%M:%S)" "$*" >&2; }
die() { log "ERROR: $*"; exit 1; }

vm_active() { systemctl is-active --quiet "$VM_UNIT"; }
watchdog_active() { systemctl is-active --quiet "$WATCHDOG_UNIT"; }
vm_pid() { systemctl show -p MainPID --value "$VM_UNIT"; }

desktop_uid() { id -u "$DESKTOP_USER"; }
desktop_ready() { [ -S "/run/user/$(desktop_uid)/wayland-0" ]; }

qmp() { python3 -I "$BENCH_DIR/qmp.py" "$@"; }

now_epoch() { date +%s; }

TERM_GRACE_SECS=5
STOP_WAIT_SECS=20

kill_vm() {
    vm_active || return 0
    systemctl kill -s TERM "$VM_UNIT" 2>/dev/null
    local waited=0
    while vm_active && [ "$waited" -lt "$TERM_GRACE_SECS" ]; do sleep 1; waited=$((waited + 1)); done
    vm_active && systemctl kill -s KILL "$VM_UNIT" 2>/dev/null
    waited=0
    while vm_active && [ "$waited" -lt "$STOP_WAIT_SECS" ]; do sleep 1; waited=$((waited + 1)); done
    ! vm_active
}
