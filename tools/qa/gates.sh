#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/qa/gates.sh -- the MINIMUM set of gates for a change, by level.
#
#   gates.sh --changed [--base REF] [--level quick|full|nightly | --merge] [--run] [--jobs N] [--counter red|all|off] [--known-red] [--keep]
#   gates.sh --changed --only tokens,softui --run     explicit gates, same runner + classification
#   gates.sh --list [--level L]       manifest table (tools/qa/gates.tsv)
#   gates.sh --check                  manifest vs tools/*/run.sh + tools/qa/runners.tsv (new gate without a row = error)
#   gates.sh --times                  last measured run time per gate, without the wait in the heavy queue (from earlier --run)
#
# --changed prints the gates for the files changed against BASE (default
# origin/main, three-dot) plus uncommitted files. Without --run it only prints
# (dry run). With --run every gate runs through /root/jarvis/bin/heavy (the
# server-wide slot limit applies), the log is classified by tools/qa/redcheck.sh
# ("expected red" from tools/qa/expected-red.txt vs "NEW red") and the exit code
# is 1 only on NEW red.
#
# Levels (cumulative): quick = fast/representative gates of the touched areas
# (aim: minutes), full = + all other gates of the touched areas (before a merge),
# nightly = ALL gates, ignores the paths (cron on main).
# --changed defaults to level quick (iteration); --merge = level full (before the merge). --run starts 8 gates in
# parallel (--jobs); a NEW red gate is re-run on the merge-base (old main) while the other gates still run
# (--counter red, default); --counter all starts the old-main run together with every gate; off = never.
# Red on old main too = PREEXISTING, not a new red.  The answer is recorded (lastgreen.py), and from then on a selection by path
# leaves the gate out: its verdict would be ignored anyway.  The nightly run re-checks those gates on main; --only and --known-red
# run them here.
# GATES_RED_LOGS=DIR keeps the full log of every red gate (the rest of $OUT is removed).
# --run first runs the English new-code guard (tools/english/count.py --diff BASE, ENG-3): German in an added line stops everything (exit 1).
# So does a branch that adds clicks on fixed positions or long waits without a reason (tools/unify/count.py --diff BASE).
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
QA=$ROOT/tools/qa
GROOT=""   # --root DIR: select/run the gates of ANOTHER worktree (manifest + redcheck stay from here)
HEAVY=${GATES_HEAVY:-/root/jarvis/bin/heavy}
TIMES=${GATES_TIMES:-${XDG_CACHE_HOME:-${HOME:-/tmp}/.cache}/osum-gates/times.tsv}

usage() { sed -n '2,/^set -uo pipefail/p' "$0" | sed '$d'; }

mode=""; BASE=origin/main; LEVEL=""; RUN=0; JOBS=8; KEEP=0; ONLY=""; COUNTER=red; RUN_KNOWN_RED=0
while [[ $# -gt 0 ]]; do
    case $1 in
        --changed|--list|--check|--times) mode=$1 ;;
        --base) BASE=$2; shift ;;
        --level) LEVEL=$2; shift ;;
        --merge) LEVEL=full ;;
        --counter) COUNTER=$2; shift ;;
        --run) RUN=1 ;;
        --jobs) JOBS=$2; shift ;;
        --keep) KEEP=1 ;;
        --known-red) RUN_KNOWN_RED=1 ;;
        --root) GROOT=$2; shift ;;   # run in this worktree instead of the current one
        --only) ONLY=$2; shift ;;   # comma list of gates: skip the selection
        -h|--help) usage; exit 0 ;;
        *) echo "unknown option $1" >&2; exit 2 ;;
    esac
    shift
done
[[ -n $mode ]] || { usage; exit 2; }
case $COUNTER in red|all|off) ;; *) echo "--counter takes red, all or off" >&2; exit 2 ;; esac
if [[ -z $LEVEL ]]; then [[ $mode == --changed ]] && LEVEL=quick || LEVEL=full; fi

case $mode in
--check) python3 -I $QA/gen-manifest.py --check && python3 -I $QA/coverage.py; exit $? ;;
--times)
    [[ -f $TIMES ]] && sort -t$'\t' -k2 -rn "$TIMES" | awk -F'\t' '!s[$1]++{printf "%-14s %6d s  %s  %s\n",$1,$2,$3,$4}' || echo "no times yet ($TIMES)"
    exit 0 ;;
--list)
    awk -F'\t' -v l="$LEVEL" 'BEGIN{ok["quick"]="quick"; ok["full"]="quick full"; ok["nightly"]="quick full nightly"}
        NR>1 && index(" " ok[l] " ", " " $2 " ") {printf "%-14s %-8s %-14s %s\n",$1,$2,$3,$6; n++}
        END{printf "%d gates at level %s\n", n, l}' "$QA/gates.tsv"
    exit 0 ;;
esac

# --changed
[[ -n $GROOT ]] && cd "$GROOT"
CH=$(mktemp)
trap 'rm -f "$CH"' EXIT
{ git diff --name-only "$BASE"...HEAD 2>/dev/null; git diff --name-only HEAD 2>/dev/null; git ls-files --others --exclude-standard; } | sort -u > "$CH"
NCH=$(wc -l < "$CH")
# notes go to stderr (prefixed '#'), the gate names to stdout
LEFT_OUT=()   # selected by path, but known to be red on the base
leave_out_known_red() {
    local gate red kept=()
    red=" $(python3 -I $QA/lastgreen.py known-red "$BASE" | tr '\n' ' ') "
    for gate in "${SEL[@]}"; do
        if [[ $red == *" $gate "* ]]; then LEFT_OUT+=("$gate"); else kept+=("$gate"); fi
    done
    SEL=("${kept[@]}")
}
say_left_out() {
    [[ ${#LEFT_OUT[@]} -eq 0 ]] || echo "known red on $BASE, not run (--known-red runs them): ${LEFT_OUT[*]}"
}
if [[ -n $ONLY ]]; then
    IFS=, read -r -a SEL <<<"$ONLY"
else
    mapfile -t SEL < <(python3 -I $QA/gates-select.py --level "$LEVEL" --explain ${GATES_MANIFEST:+--manifest "$GATES_MANIFEST"} < "$CH")
    [[ $LEVEL == nightly || $RUN_KNOWN_RED -eq 1 ]] || leave_out_known_red
fi
echo "base=$BASE level=$LEVEL changed_files=$NCH gates=${#SEL[@]}"
printf '  %s\n' "${SEL[@]}"
say_left_out
[[ $RUN -eq 1 ]] || { echo "(dry run -- add --run to execute through heavy)"; exit 0; }
if ! python3 -I tools/english/count.py --diff "$BASE" > "$CH.eng" 2>&1; then
    echo "== english new-code guard (count.py --diff $BASE) FAILED =="; head -30 "$CH.eng"; rm -f "$CH.eng"
    echo "gates: not run, German in new lines blocks the merge"; exit 1
fi
rm -f "$CH.eng"
if ! python3 -I "$QA/../unify/count.py" --diff "$BASE"; then
    echo "gates: not run, new test steps depend on fixed positions or on time (tools/unify/areas.py)"; exit 1
fi
[[ ${#SEL[@]} -gt 0 ]] || { echo "nothing to run"; exit 0; }

OUT=$(mktemp -d); mkdir -p "$(dirname "$TIMES")"
OLD_TREE=$OUT/oldmain
cleanup() {
    rm -f "$CH"
    [[ -e $OLD_TREE ]] && { git worktree remove --force "$OLD_TREE" 2>/dev/null; git worktree prune; }
    [[ $KEEP -eq 1 ]] && echo "logs kept in $OUT" || rm -rf "$OUT"
}
trap cleanup EXIT

RUNNERS=$QA/runners.tsv
SKIP_RC=125

runner_field() { # gate field(2=command,3=requires)
    awk -F'\t' -v g="$1" -v f="$2" 'NR>1 && $1==g {print $f; exit}' "$RUNNERS"
}

runner_command() { # gate
    local c; c=$(runner_field "$1" 2)
    [[ -n $c ]] && printf '%s' "$c" || printf 'bash tools/%s/run.sh' "$1"
}

redcheck_key() { # gate: script path under tools/ without .sh
    local k
    k=$(runner_command "$1" | grep -oE 'tools/[A-Za-z0-9_./-]+\.sh' | head -1)
    [[ -n $k ]] && k=${k#tools/} && printf '%s' "${k%.sh}" || printf '%s/run' "$1"
}

missing_input() { # gate: first unmet requirement or empty
    local r; r=$(runner_field "$1" 3)
    local item name
    for item in ${r//,/ }; do
        case $item in
            -) ;;
            env:*) name=${item#env:}; [[ -n ${!name:-} ]] || { printf '%s' "$item"; return; } ;;
            *) [[ -e $item ]] || { printf '%s' "$item"; return; } ;;
        esac
    done
}

gate_minutes() { # gate: heavy time limit in minutes (default 90)
    awk -F'\t' -v g="$1" 'NR>1 && $1==g {print $2}' "$QA/timelimits.tsv" 2>/dev/null | head -1
}

ensure_old_tree() { # merge-base worktree, created once even when several jobs ask at the same time
    (
        flock 9
        [[ -e $OLD_TREE ]] || git worktree add -q --detach "$OLD_TREE" "$(git merge-base "$BASE" HEAD)" >/dev/null 2>&1
    ) 9> "$OUT/oldmain.lock"
    [[ -e $OLD_TREE ]]
}

run_command() { # gate tree logfile -> exit code of the gate; logfile.started = when the gate left the queue
    local cmd minutes
    # own scratch dir per run: the branch run and the old-main counter run of one gate must not share /tmp/look-run
    export LOOKTMP; LOOKTMP=$(mktemp -d "$OUT/scratch.XXXXXX")
    cmd=$(runner_command "$1")
    cmd=${cmd//@OUT@/$OUT/$1.dir}
    # stamped inside heavy: the time before it is queue wait, not the gate's run time
    cmd="date +%s > $(printf %q "$3.started"); $cmd"
    minutes=$(gate_minutes "$1")
    if [[ -x $HEAVY ]]; then (cd "$2" && HEAVY_TIMELIMIT=${minutes:-90} "$HEAVY" bash -c "$cmd") > "$3" 2>&1
    else (cd "$2" && bash -c "$cmd") > "$3" 2>&1; fi
}

known_red() { # gate: 0 when the last-green record says it was red on the base already
    python3 -I $QA/lastgreen.py preexisting "$1" "$BASE" > /dev/null
}

record_on_old_main() { # gate rc: what the counter run said, so that the next branch does not have to ask again
    local status=green
    # killed or out of time says nothing about the gate
    [[ $2 -eq $SKIP_RC || $2 -eq 124 || $2 -ge 128 ]] && return 0
    bash $QA/redcheck.sh "$(redcheck_key "$1")" "$OUT/$1.old.log" "$2" > /dev/null || status=red
    printf '%s\t%s\n' "$1" "$status" > "$OUT/$1.old.verdict"
    python3 -I $QA/lastgreen.py record "$OUT/$1.old.verdict" "$(git -C "$OLD_TREE" rev-parse HEAD)"
}

run_counter() { # gate: the same gate on old main; recorded in $OUT/<gate>.old.rc
    local g=$1 script rc
    # The verdict never reads the counter run of a known red, so running it only burns a second gate slot.
    known_red "$g" && return 0
    script=$(redcheck_key "$g")
    ensure_old_tree || { echo "no old-main worktree" > "$OUT/$g.old.log"; return 0; }
    if [[ ! -f $OLD_TREE/tools/$script.sh ]]; then
        echo "gate does not exist on old main (new gate)" > "$OUT/$g.old.log"; return 0
    fi
    mkdir -p "$OUT/$g.dir"
    run_command "$g" "$OLD_TREE" "$OUT/$g.old.log"
    rc=$?
    echo "$rc" > "$OUT/$g.old.rc"
    record_on_old_main "$g" "$rc"
}

is_new_red() { # gate: 0 when the branch log of the gate is red and not an expected red
    local g=$1 rc
    rc=$(cat "$OUT/$g.rc" 2>/dev/null || echo 99)
    [[ $rc -ne 0 && $rc -ne $SKIP_RC ]] && ! bash $QA/redcheck.sh "$(redcheck_key "$g")" "$OUT/$g.log" "$rc" > /dev/null
}

run_one() { # gate
    local g=$1 t0 t1 started rc cmd miss
    t0=$(date +%s)
    cmd=$(runner_command "$g")
    miss=$(missing_input "$g")
    if [[ $cmd == "-" ]]; then
        echo "no runner (documentation row)" > "$OUT/$g.log"; rc=$SKIP_RC
    elif [[ -n $miss ]]; then
        echo "missing input: $miss" > "$OUT/$g.log"; rc=$SKIP_RC
    else
        mkdir -p "$OUT/$g.dir"
        run_command "$g" "$PWD" "$OUT/$g.log"; rc=$?
    fi
    t1=$(date +%s)
    echo "$rc" > "$OUT/$g.rc"
    started=$(cat "$OUT/$g.log.started" 2>/dev/null || echo "$t0")
    [[ $rc -eq $SKIP_RC ]] || printf '%s\t%d\t%s\t%s\twait=%d\n' "$g" $((t1 - started)) "$(date +%F)" "rc=$rc" $((started - t0)) >> "$TIMES"
    [[ $COUNTER == red ]] && is_new_red "$g" && run_counter "$g"
    return 0
}
for g in "${SEL[@]}"; do
    # wait -n hands on the exit code of the finished job: a failed job must not lift the limit
    while (( $(jobs -rp | wc -l) >= JOBS )); do wait -n 2>/dev/null || true; done
    run_one "$g" &
    # "test && job &" would start a job that just fails when the test is false
    if [[ $COUNTER == all ]]; then run_counter "$g" & fi
done
wait

red_on_old_main() { # gate: 0 when the counter run on old main was red as well
    local rc
    rc=$(cat "$OUT/$1.old.rc" 2>/dev/null) || { [[ -f $OUT/$1.old.log ]] && echo "   counter run skipped: $(head -1 "$OUT/$1.old.log")"; return 1; }
    if [[ $rc -eq 0 ]]; then echo "   counter run on old main: green -> the red comes from this branch"; return 1; fi
    echo "   PREEXISTING red: the same gate is red on old main (exit $rc), not caused by this change"
}

new_total=0; skipped=0
for g in "${SEL[@]}"; do
    rc=$(cat "$OUT/$g.rc" 2>/dev/null || echo 99)
    echo "== $g (exit $rc) =="
    if [[ $rc -eq $SKIP_RC ]]; then
        echo "   SKIP: $(head -1 "$OUT/$g.log")"; skipped=$((skipped + 1)); continue
    fi
    status=green
    verdict=$(bash $QA/redcheck.sh "$(redcheck_key "$g")" "$OUT/$g.log" "$rc") || status=red
    printf '%s\n' "$verdict" | sed 's/^/   /'
    if [[ $status == red ]] && ! python3 -I $QA/lastgreen.py preexisting "$g" "$BASE" && ! red_on_old_main "$g"; then new_total=$((new_total + 1)); fi
    [[ -n ${GATES_RESULTS:-} ]] && printf '%s\t%s\n' "$g" "$status" >> "$GATES_RESULTS"
    tail -2 "$OUT/$g.log" | sed 's/^/   | /'
    [[ $status == red && -n ${GATES_RED_LOGS:-} ]] && mkdir -p "$GATES_RED_LOGS" && cp "$OUT/$g.log" "$GATES_RED_LOGS/$g.log"
done
say_left_out
echo "gates: ${#SEL[@]} selected, ${#LEFT_OUT[@]} known red left out, $skipped skipped, $new_total with NEW red"
[[ $new_total -eq 0 ]]
