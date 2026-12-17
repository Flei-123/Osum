#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Host gate of the start menu search core: calculator parser, shared sort key, provider registry/merge, index lines.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
rc=0
for t in host host_rows host_bus; do
    if ! FIRNLIB="$PWD/lib" "$FIRNC" --profile=app "tools/startsearch/$t.fi" -o "$T/$t" > "$T/$t.build" 2>&1; then
        echo "FAIL  build $t"; grep -v '^warning' "$T/$t.build" | head -20; rc=1; continue
    fi
    "$T/$t" > "$T/$t.out"; prc=$?
    grep '^FAIL' "$T/$t.out" | head -20
    echo "startsearch $t: $(tail -1 "$T/$t.out") (exit $prc)"
    [ "$prc" = 0 ] || rc=1
done
# the launcher itself must still compile with every provider registered
if FIRNLIB="$PWD/lib" "$FIRNC" -o "$T/launcher.o" kernel/user/launcher.fi > "$T/l.build" 2>&1; then
    echo "OK    launcher compiles with the provider registry"
else
    echo "FAIL  launcher does not compile"; grep -v '^warning' "$T/l.build" | head -20; rc=1
fi
sum=$(cat "$T"/host.out "$T"/host_rows.out "$T"/host_bus.out 2>/dev/null | sed -n 's/^checks=\([0-9]*\) fails=\([0-9]*\)/\1 \2/p' | awk '{c+=$1; f+=$2} END {print c+0, f+0}')
echo "STARTSEARCH: ${sum% *} checks, ${sum#* } failed"
exit $rc
