#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/posixsh/run.sh -- the system shell behaves like a POSIX shell.
# Builds kernel/user/sh.fi for the host (both compilers) and runs every case under it and under dash;
# output and exit status must match. Counter-proof: a shell that differs must be caught.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/firnenv.sh
command -v dash >/dev/null || { echo "POSIXSH: dash is missing, skipped"; exit 0; }
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

run_case() { # shell case out
    local work="$D/work"
    rm -rf "$work"; mkdir -p "$work"
    (cd "$work" && env -i PATH=/usr/bin:/bin HOME=/root LC_ALL=C timeout 20 "$1" "$2" </dev/null 2>/dev/null; echo "status=$?") > "$3"
}

for stage in 0 1; do
    cc=$FIRNC; [ "$stage" = 1 ] && cc=$FIRNC1
    if ! bash tools/posixsh/host/build.sh "$D/sh$stage" "$cc" > "$D/build$stage.log" 2>&1; then
        bad "firnc$stage does not build the shell"; head -20 "$D/build$stage.log"; continue
    fi
    for c in tools/posixsh/cases/*.sh; do
        name=$(basename "$c" .sh)
        run_case "$(command -v dash)" "$ROOT/$c" "$D/want"
        run_case "$D/sh$stage" "$ROOT/$c" "$D/got"
        if cmp -s "$D/want" "$D/got"; then ok "firnc$stage $name"; else
            bad "firnc$stage $name"; diff "$D/want" "$D/got" | head -12 | sed 's/^/        /'
        fi
    done
done

# Counter-proof: /bin/true in place of the shell must not pass any case.
run_case "$(command -v dash)" "$ROOT/tools/posixsh/cases/01-words.sh" "$D/want"
run_case /bin/true "$ROOT/tools/posixsh/cases/01-words.sh" "$D/got"
cmp -s "$D/want" "$D/got" && bad "counter-proof: a dead shell passes" || ok "counter-proof: a dead shell is caught"

echo "POSIXSH: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
