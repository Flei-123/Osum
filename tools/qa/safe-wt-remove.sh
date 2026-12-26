#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/qa/safe-wt-remove.sh -- remove ONE worker worktree, but only when nothing can be lost or broken.
# usage: safe-wt-remove.sh [--apply] <worktree-path>     (dry run by default; exit 0 = removable, 1 = kept)
# Refuses when: the path is not a registered worktree under WT_ROOT; a running/paused worker (staff.json)
# owns it; any process uses it (cwd, open fd, argv; this covers heavy jobs and nohup/setsid leftovers);
# it has uncommitted changes; or HEAD is neither merged into main nor on a remote branch.
# Call it from the worker's own run at the very end, never from a detached background job: the worktree
# may be reused by a follow-up session (incident 10.12. 08:07 UTC, netsym rerun).
set -uo pipefail
REPO=${OSUM_REPO:-/root/jarvis/projects/u_DiS4in7esMF1/osum}
ROOT=${WT_ROOT:-/root/jarvis/data/staff_wt/orientos}
STAFF_JSON=${STAFF_JSON:-/root/jarvis/data/staff.json}
APPLY=0
if [[ ${1:-} == --apply ]]; then APPLY=1; shift; fi
WT=${1:-}
[[ -n $WT ]] || { echo "usage: safe-wt-remove.sh [--apply] <worktree-path>" >&2; exit 2; }
WT=$(realpath -m "$WT")

keep() { echo "KEEP   $WT: $1"; exit 1; }

[[ $WT == "$ROOT"/* ]] || keep "not under $ROOT"
# No grep -q: it closes the pipe at the first hit, and pipefail then reports git's SIGPIPE as "not registered".
git -C "$REPO" worktree list --porcelain | grep -xF "worktree $WT" > /dev/null || keep "not a registered worktree"

# A paused worker auto-resumes into the same path, so only finished workers release it.
if [[ -f $STAFF_JSON ]]; then
    owner=$(python3 -I - "$STAFF_JSON" "$WT" <<'PY'
import json, sys
nodes = json.load(open(sys.argv[1])).get("nodes", {})
nodes = nodes.values() if isinstance(nodes, dict) else nodes
for n in nodes:
    wt = n.get("worktree") or {}
    if wt.get("path") == sys.argv[2] and n.get("status") in ("running", "paused"):
        print(n.get("name") or n.get("id")); break
PY
)
    [[ -z $owner ]] || keep "owned by a $owner worker that is still active"
fi

# $$ and its subshells are skipped: our own argv contains the path.
for p in /proc/[0-9]*; do
    pid=${p#/proc/}
    [[ $pid == "$$" || $pid == "$BASHPID" ]] && continue
    [[ $(awk '{print $4}' "$p/stat" 2> /dev/null) == "$$" ]] && continue
    hit=$({ readlink "$p/cwd"; ls -l "$p/fd" 2> /dev/null | awk '{print $NF}'; tr '\0' '\n' < "$p/cmdline"; } 2> /dev/null | grep -m1 -E "^${WT}(/|$)|${WT}/")
    [[ -z $hit ]] || keep "in use by pid $pid ($(tr '\0' ' ' < "$p/cmdline" 2> /dev/null | cut -c1-80))"
done

[[ -z $(git -C "$WT" status --porcelain 2> /dev/null | grep -v '\.gauntlet-shots') ]] || keep "uncommitted changes"

git -C "$REPO" fetch -q origin 2> /dev/null
BASE=refs/remotes/origin/main
git -C "$REPO" rev-parse -q --verify $BASE > /dev/null || BASE=refs/heads/main
head=$(git -C "$WT" rev-parse HEAD)
merged=no; git -C "$REPO" merge-base --is-ancestor "$head" $BASE 2> /dev/null && merged=yes
pushed=$(git -C "$REPO" for-each-ref --contains "$head" --format=x refs/remotes/origin | head -1)
[[ $merged == yes || -n $pushed ]] || keep "HEAD is neither merged nor pushed"

echo "REMOVE $WT (merged=$merged)"
[[ $APPLY -eq 1 ]] || exit 0
branch=$(git -C "$WT" symbolic-ref -q --short HEAD || true)
git -C "$REPO" worktree remove --force "$WT" || keep "git worktree remove failed"
# Only a merged branch may go: an unmerged one is the only copy of the commits besides the remote.
if [[ -n $branch && $merged == yes ]]; then git -C "$REPO" branch -D "$branch" > /dev/null 2>&1; fi
exit 0
