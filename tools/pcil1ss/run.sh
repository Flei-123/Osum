#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate "pcil1ss": PCIe L1 PM Substates plan (lib/pcie/l1ss) against a Python model + mutants, host only.
#   bash tools/pcil1ss/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin PCIL1SS
D=$(mktemp -d); trap 'rm -rf "$D"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$1"; }

. tools/pcil1ss/host.sh
echo "== lib/pcie/l1ss against the Python model =="
host_oracle
echo "== mutants =="
host_mutants
summary_emit "$pass" "$fail" 30
