#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
OUT=$1; shift
mkdir -p "$OUT"
rc=0
for p in "$@"; do
    FIRNLIB="$PWD/lib" "$FIRNC" -c --profile=app -o "$OUT/$p.o" "kernel/app/$p.fi" > "$OUT/$p.err" 2>&1 \
        && ld -T kernel/user/user.ld -o "$OUT/$p.elf" "$OUT/$p.o" 2> "$OUT/$p.lderr" \
        && strip --strip-all "$OUT/$p.elf" \
        || { echo "ERROR: $p does not build"; head -15 "$OUT/$p.err" "$OUT/$p.lderr"; rc=1; }
done
exit $rc
