#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
GPUEU_BIN=${GPUEU_BIN:-/root/jarvis/data/gpueu/bin}
GPUEU_GEN=${GPUEU_GEN:-skl}
src=${1:?usage: asm.sh kernel.asm}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
"$GPUEU_BIN/i965_asm" -g "$GPUEU_GEN" -t bin -o "$T/k.bin" "$src"
[ -s "$T/k.bin" ] || { echo "asm.sh: empty output for $src" >&2; exit 1; }
"$GPUEU_BIN/i965_disasm" --gen="$GPUEU_GEN" --input-path="$T/k.bin" > "$T/k.txt"
if grep -q '\*\*\*' "$T/k.txt"; then
    echo "asm.sh: invalid instruction in the disassembly of $src" >&2
    grep '\*\*\*' "$T/k.txt" >&2
    exit 1
fi
od -An -v -tx4 -w16 "$T/k.bin" | awk '{ printf "0x%s, 0x%s, 0x%s, 0x%s,\n", $1, $2, $3, $4 }'
