#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `devpush`: the push flow against a fake device, and the build step push.sh uses.
set -uo pipefail
cd "$(dirname "$0")/../.."
fail=0
python3 -m unittest -q tools/devpush/test_push.py || fail=1
OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT
(
    . tools/lib/firnenv.sh
    . tools/lib/userprog.sh
    as --64 -o "$OUT/crt.o" kernel/user/crt.s \
        && up_build "$FIRNC" kill "$OUT/kill.o" "$OUT/kill.elf" "$OUT/crt.o" kernel/user/user.ld 0 && test -s "$OUT/kill.elf"
) || fail=1
if [ "$fail" = 0 ]; then echo "DEVPUSH: passed"; else echo "DEVPUSH: failed"; fi
exit "$fail"
