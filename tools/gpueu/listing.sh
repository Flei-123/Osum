#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gpueu/listing.sh [programs] -- Mesa reads the machine code of random programs, prints it and assembles the text again. Its
#   assembler knows the rules of the hardware, and the result must be the same bytes: no field may carry anything Mesa does not see.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FIRNLIB="${EU_LIB:-$PWD/lib}" "$FIRNC" --profile=app tools/gpueu/code.fi -o "$T/code" > "$T/log" 2>&1 || { echo "FAIL  build code"; grep -A4 '^error' "$T/log" | head -20; exit 1; }
round_trip() { # <generation> <Mesa name> [registers for values, the others go to memory]
    local d="$T/$1.${3:-all}"; mkdir "$d"
    "$T/code" "$1" "${COUNT:-60}" 1 60 "${3:-0}" > "$d/own.hex" || { echo "FAIL  gen$1: $(tail -1 "$d/own.hex")"; return 1; }
    python3 -I -c 'import sys,struct
sys.stdout.buffer.write(b"".join(struct.pack("<4I",*(int(w,16) for w in l.split())) for l in sys.stdin))' < "$d/own.hex" > "$d/own.bin"
    tools/gpuref/inside.sh "$d" brw_disasm --gen="$2" --input-path=/work/own.bin > "$d/own.asm" 2> "$d/err" || { echo "FAIL  gen$1: disassembler"; head -5 "$d/err"; return 1; }
    tools/gpuref/inside.sh "$d" brw_asm -g "$2" -t bin -o /work/mesa.bin /work/own.asm > "$d/err" 2>&1 || { echo "FAIL  gen$1: Mesa refuses the code"; head -${LINES_SHOWN:-20} "$d/err"; [ -z "${KEEP:-}" ] || cp "$d/own.asm" "$KEEP"; return 1; }
    od -An -v -tx4 -w16 "$d/mesa.bin" | sed 's/^ //' > "$d/mesa.hex"
    if ! diff "$d/mesa.hex" "$d/own.hex" > "$d/diff"; then
        echo "FAIL  gen$1: $(grep -c '^>' "$d/diff") instructions differ (< Mesa, > own)"; head -${LINES_SHOWN:-20} "$d/diff"; [ -z "${KEEP:-}" ] || cp "$d/own.asm" "$KEEP"; return 1
    fi
    echo "OK    gen$1, ${3:-all} registers for values: $(wc -l < "$d/own.hex") instructions of random programs pass Mesa's checks and come back unchanged"
}
COUNT=${1:-60}
rc=0
round_trip 9 skl || rc=1
round_trip 12 tgl || rc=1
round_trip 9 skl 5 || rc=1
round_trip 12 tgl 5 || rc=1
exit $rc
