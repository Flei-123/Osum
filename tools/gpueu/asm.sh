#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Assembles one EU kernel with Mesa's brw_asm and prints it as C words (four per line). The platform comes from the file
# name (kernel.tgl.asm = Tiger Lake, anything else = Skylake/Kaby Lake Gen9); GPUEU_GEN overrides it. The tools come from
# tools/gpueu/build_brw_asm.sh. The disassembly of the result must contain no invalid instruction.
set -euo pipefail
GPUEU_BIN=${GPUEU_BIN:-/root/jarvis/data/gpueu/bin}
src=${1:?usage: asm.sh kernel[.tgl].asm}
case "$(basename "$src" .asm)" in
    *.tgl) default_gen=tgl ;;
    *) default_gen=skl ;;
esac
gen=${GPUEU_GEN:-$default_gen}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
"$GPUEU_BIN/brw_asm" -g "$gen" -t bin -o "$T/k.bin" "$src"
[ -s "$T/k.bin" ] || { echo "asm.sh: empty output for $src" >&2; exit 1; }
"$GPUEU_BIN/brw_disasm" --gen="$gen" --input-path="$T/k.bin" > "$T/k.txt"
if grep -q '\*\*\*' "$T/k.txt"; then
    echo "asm.sh: invalid instruction in the disassembly of $src" >&2
    grep '\*\*\*' "$T/k.txt" >&2
    exit 1
fi
od -An -v -tx4 -w16 "$T/k.bin" | awk '{ printf "0x%s, 0x%s, 0x%s, 0x%s,\n", $1, $2, $3, $4 }'
