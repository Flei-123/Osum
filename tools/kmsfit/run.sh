#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/kmsfit/run.sh -- where the mirrored screen lands on another monitor (shim/include/osum/kmsfit.h), host test with
# negative controls. The atomic commit that uses it needs two outputs and is measured on the device only.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh; summary_begin KMSFIT
. tools/lib/tmpdir.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"; trap 'rm -rf "$D"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
HDR=compat/linuxkpi/shim/include/osum/kmsfit.h

# run <include dir>: 0 = built and every promise kept.
run() { cc -Wall -Werror -I "$1" tools/kmsfit/fit_test.c -o "$D/t" > "$D/o.txt" 2>&1 && "$D/t" > "$D/o.txt" 2>&1; }
run compat/linuxkpi/shim/include && ok "fit: $(grep -c '^OK ' "$D/o.txt") promises" || { bad "fit"; cat "$D/o.txt"; }

mutate() {
    mkdir -p "$D/$1/osum"
    sed "$2" "$HDR" > "$D/$1/osum/kmsfit.h"
    if cmp -s "$HDR" "$D/$1/osum/kmsfit.h"; then bad "control $1: the sed changed nothing"
    elif run "$D/$1"; then bad "control $1: test stays green"
    else ok "control $1: test goes red"; fi
}
mutate stretch 's/struct lkpi_kms_rect r = { 0, 0, w, h };/&\n\treturn r;/'
mutate corner  's|r.x = (w - r.width) / 2;|r.x = 0;|'
mutate crop    's/ >= (unsigned long long)src_h \* w)/ < (unsigned long long)src_h * w)/'

summary_emit "$pass" "$fail" 4
