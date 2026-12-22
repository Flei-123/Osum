#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/qa/bisect-gate.sh GATE GOOD [BAD] -- find the commit that turned GATE red.
#
# Prints exactly one verdict line:
#   first bad commit: <sha> <subject>
#   not reproducible: ...   (green on a re-run of BAD: flaky or load dependent)
#   no code cause: ...      (red on GOOD too: environment or flaky)
#   inconclusive: ...
set -uo pipefail
GATE=${1:?gate}; GOOD=${2:?good commit}; BAD=${3:-origin/main}
QA=$(cd "$(dirname "$0")" && pwd)
REPO=${OSUM_REPO:-$(cd "$QA/../.." && pwd)}
UNJUDGED=125
TMP=$(mktemp -d "${TMPDIR:-/tmp}/qa-bisect.XXXXXX")
WT=$TMP/tree
cleanup() { git -C "$REPO" worktree remove --force "$WT" >/dev/null 2>&1; rm -rf "$TMP"; }
trap cleanup EXIT
git -C "$REPO" worktree add -q --detach "$WT" "$BAD" || { echo "inconclusive: no worktree for $BAD"; exit 2; }

# The probe reads the gate's own verdict. The exit code of gates.sh cannot be used: with the commit
# itself as base, a red gate is red on "old main" too, counts as PREEXISTING and exits 0.
cat > "$TMP/probe.sh" <<PROBE
#!/usr/bin/env bash
: > "$TMP/verdict"
GATES_RESULTS="$TMP/verdict" bash "$QA/gates.sh" --root "$WT" --changed --only "$GATE" --run --jobs 1 \\
    --counter off --base HEAD > "$TMP/gate.log" 2>&1
grep -q ' SKIP: ' "$TMP/gate.log" && exit $UNJUDGED
grep -qP '\\tgreen\$' "$TMP/verdict" && exit 0
grep -qP '\\tred\$' "$TMP/verdict" && exit 1
exit $UNJUDGED
PROBE

probe_at() { git -C "$WT" checkout -q --detach "$1" && bash "$TMP/probe.sh"; }

probe_at "$BAD"
case $? in
    0) echo "not reproducible: green on a re-run of ${BAD:0:9}, flaky or load dependent"; exit 0 ;;
    1) ;;
    *) echo "inconclusive: $GATE cannot be judged on ${BAD:0:9}"; exit 0 ;;
esac
probe_at "$GOOD"
case $? in
    0) ;;
    1) echo "no code cause: red on the last green ${GOOD:0:9} too, environment or flaky"; exit 0 ;;
    *) echo "inconclusive: $GATE cannot be judged on ${GOOD:0:9}"; exit 0 ;;
esac

cd "$WT" || exit 2
if git bisect start "$BAD" "$GOOD" >/dev/null 2>&1 && git bisect run bash "$TMP/probe.sh" >/dev/null 2>&1; then
    echo "first bad commit: $(git log -1 --format='%h %s' refs/bisect/bad)"
else
    echo "inconclusive: bisect could not narrow ${GOOD:0:9}..${BAD:0:9} down"
fi
git bisect reset >/dev/null 2>&1
