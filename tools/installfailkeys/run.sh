#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/installfailkeys/run.sh -- every installer failure key resolves to a de+en message.
#   bash tools/installfailkeys/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
python3 -I tools/install/failkeys.py
rc=$?
# counter-proof: a digit offset must make the checker fail
python3 -I tools/install/failkeys.py 18 > /dev/null 2>&1 && { echo "  FAIL  counter-proof: digit offset 18 passed"; rc=1; }
exit $rc
