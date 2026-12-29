#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/kernel/pack.sh KERNEL.elf OUT.mb -- compressed, self-unpacking kernel image (boot/unpack).
set -euo pipefail
ELF=$(realpath "${1:?usage: pack.sh KERNEL.elf OUT.mb}")
OUT=$(realpath -m "${2:?usage: pack.sh KERNEL.elf OUT.mb}")
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
mkdir "$W/src"
cp boot/common/inflate.fi boot/common/mem.fi boot/unpack/*.fi "$W/src/"
# No vector code: SSE is not switched on this early.
FIRNLIB=$PWD/lib "$FIRNC" -c "$W/src/main.fi" -o "$W/main.o" --profile=kernel --opt-level=release-safe --no-pass=vectorize
python3 -I tools/kernel/packkernel.py "$ELF" "$OUT" "$W/main.o"
