#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
FIRNLIB="$PWD/lib" "$FIRNC" --profile=app tools/wlanprof/host.fi -o "$T/host" > "$T/build.txt" 2>&1 \
    || { echo "FAIL  build host"; grep -v '^warning' "$T/build.txt" | head -20; exit 1; }
"$T/host" > "$T/out.txt"; prc=$?
grep '^FAIL' "$T/out.txt" | head -20
checks=$(sed -n "s/^checks=\([0-9]*\) fails=.*/\1/p" "$T/out.txt")
fails=$(sed -n "s/^checks=.* fails=\([0-9]*\)/\1/p" "$T/out.txt")
echo "WLANPROF: ${checks:-0} passed, ${fails:-1} failed"
[ "$prc" = 0 ]
