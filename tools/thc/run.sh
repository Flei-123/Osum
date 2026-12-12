#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate "thc": Intel THC touch/pen driver (lib/thc + store package intelthc).
#   bash tools/thc/run.sh [host|all]   host = only the oracle part (seconds), all = + package and QEMU
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin THC
D=$(mktemp -d); trap 'rm -rf "$D"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$1"; }
MODE=${1:-all}

. tools/thc/host.sh
echo "== lib/thc against the Python model =="
host_oracle
host_constants
host_module_channel
echo "== mutants =="
host_mutants

if [ "$MODE" = all ]; then
    . tools/thc/vm.sh
    echo "== package and QEMU =="
    vm_part
fi
summary_emit "$pass" "$fail" 60
