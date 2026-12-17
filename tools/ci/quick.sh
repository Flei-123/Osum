#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/ci/quick.sh -- the mandatory CI stage: fast host gates + one QEMU smoke per profile, budget 15 minutes.
#
#   quick.sh [--base REF] [--jobs N]    run the stage (gates go through tools/qa/gates.sh -> /root/jarvis/bin/heavy)
#   quick.sh --plan                     show what runs and which profiles have no smoke yet
#   quick.sh --list | --rest            comma list of the quick gates / of all other gates (nightly stage)
#
# Exit 0 = no NEW red and within budget. Exit 1 = NEW red (gates.sh classification: known-red baseline and old main are
# respected). Exit 3 = green but slower than QUICK_BUDGET_SECS. The rest runs nightly:
#   NIGHTLY_ONLY="$(bash tools/ci/quick.sh --rest)" bash tools/qa/nightly.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
BUDGET_SECS=${QUICK_BUDGET_SECS:-900}
BASE=origin/main
JOBS=${QUICK_JOBS:-8}
OVER_BUDGET_RC=3
SELECT="python3 -I tools/ci/select.py"

while [[ $# -gt 0 ]]; do
    case $1 in
        --base) BASE=$2; shift ;;
        --jobs) JOBS=$2; shift ;;
        --plan) exec $SELECT plan ;;
        --list) exec $SELECT quick ;;
        --rest) exec $SELECT rest ;;
        -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
        *) echo "unknown option $1" >&2; exit 2 ;;
    esac
    shift
done

GATES=$($SELECT quick) || exit 2
$SELECT plan | head -1
start=$(date +%s)
bash tools/qa/gates.sh --changed --only "$GATES" --run --jobs "$JOBS" --base "$BASE"
rc=$?
elapsed=$(( $(date +%s) - start ))
echo "quick stage: rc=$rc elapsed=${elapsed}s budget=${BUDGET_SECS}s"
[[ $rc -eq 0 && $elapsed -gt $BUDGET_SECS ]] && { echo "quick stage: OVER BUDGET"; exit $OVER_BUDGET_RC; }
exit $rc
