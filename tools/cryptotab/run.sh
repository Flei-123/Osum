#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
rc=0
build() { # source binary
    "$FIRNC" --profile=app -o "$2" "$1" > "$T/build.log" 2>&1 \
        || { echo "  FAIL  $1 does not build"; grep -v RWX "$T/build.log" | head -8; return 1; }
}
if build tools/cryptotab/oracle.fi "$T/oracle" && build tools/cryptotab/oracle_std.fi "$T/oracle_std"; then
    python3 -I tools/cryptotab/check.py "$T/oracle" "$T/oracle_std" || rc=1
else
    rc=1
fi
python3 -I tools/cryptotab/lint.py . || rc=1
exit $rc
