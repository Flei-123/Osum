#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate "hwfeat": automatic hardware feature ladder (arm one feature per boot, strike on a failed boot, ban after two).
#   /root/jarvis/bin/heavy bash tools/hwfeat/run.sh [host|all]     KERNEL=<osum.mb> reuses a kernel, HWFEAT_KEEP=<dir> keeps logs
#   host = oracle + mutants only (seconds); all = + QEMU cases (about 6 minutes, 2 mutant kernels are built).
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin HWFEAT
D=$(mktemp -d); trap 'rm -rf "$D"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$1"; }
MODE=${1:-all}

. tools/hwfeat/host.sh
echo "== lib/hwfeat: oracle, Python cross check, mutants =="
host_oracle
host_cross_check
host_mutants
host_no_nowdt

if [ "$MODE" = all ]; then
    . tools/hwfeat/vm.sh
    . tools/hwfeat/cases.sh
    echo "== QEMU cases =="
    vm_cases
fi
[ -n "${HWFEAT_KEEP:-}" ] && { mkdir -p "$HWFEAT_KEEP"; cp "$D"/*.klar "$HWFEAT_KEEP/" 2>/dev/null; }
summary_emit "$pass" "$fail" 60
