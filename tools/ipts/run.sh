#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate "ipts": heatmap decode, contact detection and finger tracking (lib/ipts), host only.
#   bash tools/ipts/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin IPTS
D=$(mktemp -d); trap 'rm -rf "$D"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$1"; }

. tools/ipts/host.sh
echo "== lib/ipts against the Python model =="
host_oracle
host_constants
echo "== mutants =="
host_mutants
summary_emit "$pass" "$fail" 60
