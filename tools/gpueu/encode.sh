#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gpueu/encode.sh -- lib/gpu/eu/enc.fi against Mesa's assembler, bit for bit, for both generations.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FIRNLIB="${EU_LIB:-$PWD/lib}" "$FIRNC" --profile=app tools/gpueu/encode.fi -o "$T/encode" > "$T/log" 2>&1 || { echo "FAIL  build encode"; grep -A4 '^error' "$T/log" | head -20; exit 1; }
rc=0
compare() { # <generation> <Mesa name>
    local src="tools/gpueu/encode.$2.asm"
    cp "$src" "$T/in.asm"; tools/gpuref/inside.sh "$T" brw_asm -g "$3" -t bin -o "/work/$1.bin" /work/in.asm || { echo "FAIL  Mesa refuses $src"; rc=1; return; }
    od -An -v -tx4 -w16 "$T/$1.bin" | sed 's/^ //' > "$T/$1.mesa"
    "$T/encode" "$1" > "$T/$1.own"
    if diff "$T/$1.mesa" "$T/$1.own" > "$T/diff"; then echo "OK    gen$1: $(wc -l < "$T/$1.own") instructions identical to Mesa"
    else
        echo "FAIL  gen$1: instructions differ (< Mesa, > own)"; head -30 "$T/diff"; rc=1
    fi
}
compare 9 gen9 skl
compare 12 tgl tgl
exit $rc
