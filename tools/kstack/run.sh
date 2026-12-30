#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/kstack/run.sh -- r837 gate: the kernel stack never overflows while the desktop works.
#
#   /root/jarvis/bin/heavy bash tools/kstack/run.sh [outdir]
#
# 1. Audit machine (KVM, modern theme, default drehbuch: Esc, Start, File Explorer, Settings, ...):
#    the serial log must NOT contain `KERNEL STACK OVERFLOW` (sched.guard_check, one line per broken guard word).
# 2. The static budget of the same kernel (depth.py, README.md).
set -uo pipefail
cd "$(dirname "$0")/../.."
OUT=${1:-}
if [ -z "$OUT" ]; then OUT=$(mktemp -d /tmp/kstack-XXXXXX); trap 'rm -rf "$OUT" "$OUT-build"' EXIT; fi
export DESIGNBUILD="${DESIGNBUILD:-$OUT-build}"
bash tools/design/audit.sh "$OUT" accel=kvm > "$OUT.log" 2>&1
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  OK    $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; }
S="$OUT/serial.txt"
grep -aq 'launcher: ready' "$S" && ok "launcher up" || bad "launcher up"
grep -aq 'explorer: ready' "$S" && ok "start menu opened and Explorer started" || bad "start menu opened and Explorer started"
n=$(grep -ac 'KERNEL STACK OVERFLOW' "$S")
[ "$n" = 0 ] && ok "no KERNEL STACK OVERFLOW line" || { bad "KERNEL STACK OVERFLOW x$n"; grep -a 'KERNEL STACK OVERFLOW' "$S" | head -3; }
python3 -I tools/kstack/depth.py "$DESIGNBUILD/k0.mb.elf" && ok "stack budget of this kernel" || bad "stack budget of this kernel"
echo "kstack: $pass/$fail OK/FAIL"
[ "$fail" = 0 ]
