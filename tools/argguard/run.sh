#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/argguard/run.sh -- no required-argument check inside a command substitution.
#
#   bash tools/argguard/run.sh
#
# In `X=$(cmd "${1:?usage}")` the failed check only ends the subshell: the script goes on with an empty X, and a later
# `rm -rf "$X/root"` deletes /root. The check has to stand on its own line: : "${1:?usage}"
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh
summary_begin ARGGUARD

PATTERN='\$\([^)]*\$\{[0-9A-Za-z_]+:\?'
pass=0
fail=0
ok() { pass=$((pass + 1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$1"; }
work=$(mktemp -d)
trap 'rm -rf "${work:?}"' EXIT

scan() {
    grep -rnE --include='*.sh' --exclude-dir=.git --exclude-dir=argguard "$PATTERN" "$1"
}

if scan . > "$work/real.log"; then
    bad "required-argument checks inside \$( ): the script runs on with an empty value"
    head -20 "$work/real.log"
else
    ok "no required-argument check inside \$( )"
fi

printf 'WD=$(realpath -m "${1:?workdir}")\n' > "$work/planted.sh"
if scan "$work" > /dev/null; then
    ok "counter-proof: a planted check inside \$( ) is caught"
else
    bad "counter-proof: a planted check inside \$( ) was not caught"
fi

# The shell behaviour the rule rests on, without touching any file.
if [ "$(bash -c 'x=$(echo "${1:?}"); echo went-on' 2>/dev/null)" = went-on ]; then
    ok "inside \$( ) the check does not stop the script"
else
    bad "this shell stops on a check inside \$( ): the rule may be obsolete"
fi
if [ -z "$(bash -c ': "${1:?}"; echo went-on' 2>/dev/null)" ]; then
    ok "a check on its own line stops the script"
else
    bad "a check on its own line does not stop the script"
fi

summary_emit "$pass" "$fail" 4
