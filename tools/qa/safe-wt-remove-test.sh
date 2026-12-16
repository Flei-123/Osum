#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/qa/safe-wt-remove-test.sh -- self-test of safe-wt-remove.sh on a throwaway repo (no kernel needed).
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d); trap 'kill $(jobs -p) 2> /dev/null; rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

export OSUM_REPO=$T/repo WT_ROOT=$T/wt STAFF_JSON=$T/staff.json
git init -q -b main "$OSUM_REPO" && cd "$OSUM_REPO"
git commit -q --allow-empty -m base
mkdir -p "$WT_ROOT"
mk() { git worktree add -q -b "$1" "$WT_ROOT/$1" main; }
run() { bash "$HERE/safe-wt-remove.sh" "$@" 2>&1; }
expect() { # name expected_exit expected_text  <args...>
    local name=$1 want=$2 text=$3; shift 3
    out=$(run "$@"); rc=$?
    [[ $rc -eq $want ]] && ok "$name: exit $rc" || bad "$name: exit $rc, expected $want ($out)"
    grep -qF -- "$text" <<< "$out" && ok "$name: '$text'" || bad "$name: '$text' missing in: $out"
}

echo '{"nodes":{}}' > "$STAFF_JSON"
mk clean;  expect "merged and idle"     0 "REMOVE" "$WT_ROOT/clean"
[[ -d $WT_ROOT/clean ]] && ok "dry run keeps the directory" || bad "dry run removed it"
expect "apply"                          0 "REMOVE" --apply "$WT_ROOT/clean"
[[ ! -d $WT_ROOT/clean ]] && ok "apply removed the directory" || bad "directory still there"
git rev-parse -q --verify refs/heads/clean > /dev/null && bad "merged branch survived" || ok "merged branch deleted"

mk busy;   (cd "$WT_ROOT/busy" && exec sleep 60) &
sleep 0.3; expect "process cwd inside"  1 "in use by pid" "$WT_ROOT/busy"

mk dirty;  echo x > "$WT_ROOT/dirty/new.txt"
expect "untracked file"                 1 "uncommitted" "$WT_ROOT/dirty"

mk ahead;  git -C "$WT_ROOT/ahead" commit -q --allow-empty -m work
expect "unmerged and unpushed commit"   1 "neither merged nor pushed" "$WT_ROOT/ahead"

mk owned;  echo "{\"nodes\":{\"a\":{\"name\":\"w1\",\"status\":\"running\",\"worktree\":{\"path\":\"$WT_ROOT/owned\"}}}}" > "$STAFF_JSON"
expect "running worker owns it"         1 "still active" "$WT_ROOT/owned"
echo '{"nodes":{}}' > "$STAFF_JSON"
expect "outside WT_ROOT"                1 "not under" "$T/repo"
expect "unregistered path"              1 "not a registered" "$WT_ROOT/nope"

echo "safe-wt-remove: $pass passed, $fail failed"
[[ $fail -eq 0 ]]
