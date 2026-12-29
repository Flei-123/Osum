#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gpuir/run.sh -- gate gpuir: lib/gpu/ir on the host, then mutants of the library that must turn it red.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
rc=0
build() { FIRNLIB="$1" "$FIRNC" --profile=app tools/gpuir/test.fi -o "$2" > "$2.log" 2>&1; }
build "$PWD/lib" "$T/test" || { echo "FAIL  build"; grep -v '^warning' "$T/test.log" | head -20; exit 1; }
"$T/test" || rc=1
mutant() { # <name> <file> <sed expression>
    local d="$T/$1"
    mkdir -p "$d"; cp -r lib "$d/lib"
    sed -i "$3" "$d/lib/gpu/ir/$2"
    if cmp -s "lib/gpu/ir/$2" "$d/lib/gpu/ir/$2"; then echo "FAIL  mutant $1 changed nothing"; rc=1; rm -rf "$d"; return; fi
    if ! build "$d/lib" "$d/test"; then echo "FAIL  mutant $1 does not build"; rc=1
    elif timeout 60 "$d/test" > /dev/null 2>&1; then echo "FAIL  mutant $1 not noticed"; rc=1
    else echo "OK    mutant $1 is red"; fi
    rm -rf "$d"
}
mutant scope verify.fi 's/if !open_scope(s, .*$//'
mutant continue eval.fi 's/(\*m).paused\[d\] = (\*m).paused\[d\] | (\*m).exec/(*m).paused[d] = 0/'
mutant bounds eval.fi 's/(at as u64) + 4 > len/at == 1/'
mutant shift scalar.fi 's/let n: u32 = b & 31/let n: u32 = b \& 15/'
exit $rc
