#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gpueu/shader.sh <9|12> <8|16|32> <file.spv> -- shows the machine code of a pixel shader, read by Mesa's disassembler. For a person.
set -euo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FIRNLIB="$PWD/lib" "$FIRNC" --profile=app tools/gpueu/shader.fi -o "$T/shader" > "$T/log" 2>&1 || { grep -A4 '^error' "$T/log" | head -20; exit 1; }
"$T/shader" "$1" "$2" "$3" > "$T/hex" || { cat "$T/hex"; exit 1; }
python3 -I -c 'import sys,struct
sys.stdout.buffer.write(b"".join(struct.pack("<4I",*(int(w,16) for w in l.split())) for l in sys.stdin))' < "$T/hex" > "$T/code.bin"
name=skl; [ "$1" = 12 ] && name=tgl
tools/gpuref/inside.sh "$T" brw_disasm --gen="$name" --input-path=/work/code.bin
