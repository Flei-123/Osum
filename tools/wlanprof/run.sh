#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

build_host() {
    FIRNLIB="$1" "$FIRNC" --profile=app tools/wlanprof/host.fi -o "$T/host" > "$T/build.txt" 2>&1 \
        || { echo "FAIL  build host"; grep -v '^warning' "$T/build.txt" | head -20; return 1; }
}

build_host "$PWD/lib" || exit 1
"$T/host" > "$T/out.txt"; prc=$?
grep '^FAIL' "$T/out.txt" | head -20
checks=$(sed -n "s/^checks=\([0-9]*\) fails=.*/\1/p" "$T/out.txt")
fails=$(sed -n "s/^checks=.* fails=\([0-9]*\)/\1/p" "$T/out.txt")
echo "WLANPROF: ${checks:-0} passed, ${fails:-1} failed"

# Counter-proofs: each mutant restores one old auto-connect behaviour and must turn the host check red.
mut_fail=0
for name in space noskip nokick nosticky ignorestate nologin; do
    rm -rf "$T/mlib" "$T/mut.txt"; cp -r lib "$T/mlib"
    python3 -I tools/wlanprof/mutate.py "$name" "$T/mlib" || { mut_fail=1; continue; }
    build_host "$T/mlib" && { "$T/host" > "$T/mut.txt" 2>&1; true; }
    if grep -q '^FAIL' "$T/mut.txt" 2>/dev/null; then
        echo "mutant $name: red as expected"
    else
        echo "FAIL  mutant $name stayed green"; mut_fail=1
    fi
done
[ "$prc" = 0 ] && [ "$mut_fail" = 0 ]
