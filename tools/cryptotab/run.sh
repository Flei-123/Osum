#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
rc=0
if "$FIRNC" --profile=app -o "$T/oracle" tools/cryptotab/oracle.fi > "$T/build.log" 2>&1; then
    python3 -I tools/cryptotab/check.py "$T/oracle" || rc=1
else
    echo "  FAIL  oracle does not build"; grep -v RWX "$T/build.log" | head -8; rc=1
fi
python3 -I tools/cryptotab/lint.py . || rc=1
exit $rc
