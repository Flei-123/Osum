#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Build ONE program of kernel/user and swap it on a device in developer mode: no OTA feed, no reboot.
#   bash tools/devpush/push.sh <program> [--device <id>]
#   bash tools/devpush/push.sh <program> --rollback [--device <id>]
# Kernel changes do not travel this way; they need the OTA feed and a reboot.
set -uo pipefail
cd "$(dirname "$0")/../.."
[ $# -ge 1 ] || { sed -n '3,6p' "$0"; exit 2; }
prog=$1
case " $* " in *" --rollback "*) exec python3 tools/devpush/push.py "$@" ;; esac

OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT
. tools/lib/firnenv.sh
. tools/lib/userprog.sh      # up_build
[ -f "kernel/user/$prog.fi" ] || { echo "push failed: no program kernel/user/$prog.fi" >&2; exit 1; }
as --64 -o "$OUT/crt.o" kernel/user/crt.s || exit 1

started=$(date +%s)
if ! up_build "$FIRNC" "$prog" "$OUT/$prog.o" "$OUT/$prog.elf" "$OUT/crt.o" kernel/user/user.ld 0 "$OUT/$prog.err"; then
    echo "push failed: $prog does not build" >&2
    head -20 "$OUT/$prog.err" >&2
    exit 1
fi
echo "built $prog in $(($(date +%s) - started)) s"
python3 tools/devpush/push.py "$@" --binary "$OUT/$prog.elf"
