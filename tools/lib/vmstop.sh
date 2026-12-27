#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/lib/vmstop.sh -- end a test machine as soon as its driving script is done.
#
# WHY: a bed that only waits for the guest's own clock (kernel word wighalt=<s>) keeps an idle machine for minutes.  Measured
# 27.12.2026 over 118 runs: 3.9 h of scripts, 4.6 h of idle machines.  The clock stays as a safety net.

# osum_vm_stop <pid> <serial file>: the last step may still be reporting, so wait until the serial line has been quiet for
# 2 s (at most 10 s), then stop qemu; on SIGTERM it writes its disk images out and exits.
# VM_STOP=guest in a gate: it reads the guest's closing report or the disk image, the guest must end by itself.
osum_vm_stop() {
    local pid=$1 serial=$2 size last=-1 quiet=0 i
    [ "${VM_STOP:-}" = guest ] && return 0
    for ((i = 0; i < 20 && quiet < 4; i++)); do
        kill -0 "$pid" 2>/dev/null || return 0
        size=$(stat -c%s "$serial" 2>/dev/null || echo 0)
        if [ "$size" = "$last" ]; then quiet=$((quiet + 1)); else quiet=0; last=$size; fi
        sleep 0.5
    done
    kill "$pid" 2>/dev/null
    return 0
}
