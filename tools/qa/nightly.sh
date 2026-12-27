#!/usr/bin/env bash
set -uo pipefail
export HOME=${HOME:-/root}
REPO=${OSUM_REPO:-/root/jarvis/projects/u_DiS4in7esMF1/osum}
REPORTS=${QA_REPORT_DIR:-/root/jarvis/data/projects_kb/orientos/reports}
EXTRA=${NIGHTLY_EXTRA:-}
JOBS=${NIGHTLY_JOBS:-4}
exec 9> /run/osum-nightly.lock
flock -n 9 || { echo "nightly already running"; exit 0; }
git -C "$REPO" fetch -q origin || { echo "fetch failed"; exit 1; }
COMMIT=$(git -C "$REPO" rev-parse "${NIGHTLY_REF:-origin/main}")
WT=$(mktemp -d "${TMPDIR:-/tmp}/qa-nightly.XXXXXX")
cleanup() { git -C "$REPO" worktree remove --force "$WT" > /dev/null 2>&1; rm -rf "$WT"; }
trap cleanup EXIT
git -C "$REPO" worktree add -q --detach "$WT" "$COMMIT" || exit 1
cd "$WT" || exit 1
# helpers come from the tested commit: the checkout that holds the installed entry point lags behind main
QA=$WT/tools/qa
LG=$QA/lastgreen.py
KNOWN_RED_LIST=$(python3 -I "$LG" known-red "$COMMIT")
# gates.sh leaves a gate that is red on main out of every worker's selection, so only this run can notice that it is repaired:
# each weekday re-checks its seventh of them.
recheck_today() {
    local gate day=$(($(date +%u) - 1))
    for gate in $KNOWN_RED_LIST; do
        [[ $(($(printf '%s' "$gate" | cksum | cut -d' ' -f1) % 7)) -eq $day ]] && echo "$gate"
    done
}
nightly_gates() {
    awk -F"\t" 'NR>1 && $2=="nightly" {print $1}' tools/qa/gates.tsv
    recheck_today
    tr ',' '\n' <<< "$EXTRA"
}
GATES=${NIGHTLY_ONLY:-$(nightly_gates | awk 'NF && !seen[$0]++' | paste -sd, -)}
GUI_WD=${GUIAPPS_WD:-/root/abbilder/lapps}
if [[ ! -e $GUI_WD ]]; then
    /root/jarvis/bin/heavy bash tools/linuxapps/guiapps-prep.sh "$GUI_WD" > /dev/null 2>&1 || echo "guiapps prep failed: $GUI_WD missing, linuxapps-gui will be skipped"
fi
WINE_WD=${WINE_WD:-/root/abbilder/wine}
if [[ ! -e $WINE_WD ]]; then
    /root/jarvis/bin/heavy bash tools/linuxapps/prep-wine.sh "$WINE_WD" > /dev/null 2>&1 || echo "wine prep failed: $WINE_WD missing, wine gates will be skipped"
fi
RESULTS=$(mktemp)
LOG=$(mktemp)
STAMP=$(date -u +%Y%m%d-%H%M%S)
# a flaky red can only be diagnosed from its log, so red logs outlive the run for two weeks
RED_LOGS=$REPORTS/${STAMP}_nightly-logs
find "$REPORTS" -maxdepth 1 -type d -name '*_nightly-logs' -mtime +14 -exec rm -rf {} + 2>/dev/null
GATES_RED_LOGS=$RED_LOGS GATES_RESULTS=$RESULTS bash tools/qa/gates.sh --changed --only "$GATES" --run --jobs "$JOBS" --base HEAD > "$LOG" 2>&1
REPORT=$REPORTS/${STAMP}_nightly-gates.md
mkdir -p "$REPORTS"
declare -A KNOWN_RED=()
while IFS=$'\t' read -r gate status; do
    [[ $status == red && -n $(python3 -I "$LG" field "$gate" first_red) ]] && KNOWN_RED[$gate]=1
done < "$RESULTS"
declare -A PREV_GREEN=()
while IFS=$'\t' read -r gate status; do
    PREV_GREEN[$gate]=$(python3 -I "$LG" field "$gate" last_green)
done < "$RESULTS"
python3 -I "$LG" record "$RESULTS" "$COMMIT"
{
    echo "# Nightly gates $STAMP"
    echo "- main: $COMMIT"
    echo "- logs of red gates: $RED_LOGS"
    echo "- gates run: $(wc -l < "$RESULTS") (green $(grep -c 'green$' "$RESULTS"), red $(grep -c 'red$' "$RESULTS"))"
    echo "## Red gates"
    while IFS=$'\t' read -r gate status; do
        [[ $status == red ]] || continue
        if [[ -n ${KNOWN_RED[$gate]:-} ]]; then
            echo "- $gate: still red, first red $(python3 -I "$LG" field "$gate" first_red | cut -c1-9)"
            continue
        fi
        good=${PREV_GREEN[$gate]:-}
        if [[ -z $good ]]; then
            echo "- $gate: red, no earlier green known (no bisect)"
            continue
        fi
        echo "- $gate: NEW red since last green ${good:0:9}:"
        bash "$QA/bisect-gate.sh" "$gate" "$good" "$COMMIT" 2>&1 | tail -5 | sed 's/^/  /'
    done < "$RESULTS"
    echo "## Known red on main ($(grep -c . <<< "$KNOWN_RED_LIST") gates: workers do not run them, repair or delete them)"
    for gate in $KNOWN_RED_LIST; do python3 -I "$LG" show "$gate"; done | sort -t"$(printf '\t')" -k4 | sed 's/^/- /'
    echo "## Gate log"
    echo '```'
    grep -E '^(==|gates:|   (NEW|PREEXISTING|SKIP))' "$LOG" | head -300
    echo '```'
} > "$REPORT"
HW_JSON=$REPORTS/${STAMP}_hw-smoke.json
HW_LOG=$(mktemp)
HW_INV=$REPORTS/hwinv
if [[ -r /srv/bruecke/verwalter.key ]]; then
    python3 -E -s tools/qa/hw_walk/main.py --all-online --groups smoke --timeout 240 --allow-offline \
        --inventory-dir "$HW_INV" --json-out "$HW_JSON" > "$HW_LOG" 2>&1 || true
    {
        echo "## Hardware smoke (online devices)"
        echo "- json: $HW_JSON"
        echo "- inventory: $HW_INV"
        echo "```"
        grep -E "^(device |OK|FAIL|WARN|INFO|hw_walk:)" "$HW_LOG" | head -120
        echo "```"
    } >> "$REPORT"
fi
rm -f "$RESULTS" "$LOG" "$HW_LOG"
echo "report: $REPORT"
