#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
SMP=${ENDSTATE_SMP:-8}
OUTD=$(mktemp -d)
trap 'rm -rf "$OUTD"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
./tools/build-kernel.sh "$OUTD/k.mb" --stufe 0 > "$OUTD/build.txt" 2>&1 || { bad "kernel build"; tail -5 "$OUTD/build.txt"; echo "ENDSTATE: $pass passed, $fail failed"; exit 1; }
share() { python3 -I tools/idlepower/endstate.py "$OUTD/k.mb" "$OUTD/$1.txt" "$SMP" "$2" 15 25; }
A=$(share normal "")
B=$(share spin "idlespin")
echo "  INFO  end state (no root, $SMP vCPUs): host share per vCPU ${A} % (idlespin: ${B} %)"
grep -a -q 'kernel: done' "$OUTD/normal.txt" && ok "end state reached" || bad "end state not reached"
grep -a -q -E 'power: no root, off in [0-9]* s' "$OUTD/normal.txt" && ok "auto power-off armed" || bad "auto power-off not armed"
awk -v a="$A" 'BEGIN { exit !(a >= 0 && a < 5) }' && ok "end state: ${A} % per vCPU < 5 %" || bad "end state: ${A} % per vCPU"
awk -v b="$B" 'BEGIN { exit !(b >= 40) }' && ok "counter-proof: idlespin burns ${B} % per vCPU" || bad "counter-proof: idlespin only ${B} % per vCPU"
echo "ENDSTATE: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
