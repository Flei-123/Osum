#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/uvc/mutant.sh -- gate "uvcmutant": counter-proofs for uvcqemu. Every mutant is a source edit in a COPY of the tree;
# the uvcqemu cases named for it must go red, otherwise the gate no longer sees that failure.
#   bash tools/uvc/mutant.sh [mutant...]    mutants: noretune
#
# noretune: the stream start leaves the endpoint context at the largest alt setting (the Surface 045e:0990 failure). The camera
#   model reads the context the guest built and stops sending packets that do not match it, so frames must disappear.
set -uo pipefail
HERE="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$HERE"
MUTANTS="${*:-noretune}"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

# run_mutant <name> <file> <sed expression> <uvcqemu cases...>: the edit must change the file and the cases must fail
run_mutant() {
    local name=$1 file=$2 expr=$3
    shift 3
    local tree="$T/$name"
    mkdir -p "$tree"
    tar -C "$HERE" --exclude=.git -cf - . | tar -C "$tree" -xf -
    sed -i "$expr" "$tree/$file"
    if cmp -s "$HERE/$file" "$tree/$file"; then
        bad "$name: the edit did not change $file"
        return
    fi
    ( cd "$tree" && bash tools/uvc/qemu.sh "$@" > "$T/$name.log" 2>&1 )
    local rc=$?
    local reds
    reds=$(grep -c '^  FAIL' "$T/$name.log")
    if [ "$rc" -ne 0 ] && [ "$reds" -gt 0 ]; then
        ok "$name: uvcqemu cases ($*) turn red ($reds failed checks)"
    else
        bad "$name: mutant survived (rc=$rc, $reds failed checks)"
    fi
    rm -rf "$tree"
}

for m in $MUTANTS; do
    case "$m" in
    noretune) run_mutant noretune kernel/drv/video/uvc/uvctx.fi \
        's/    if !context_matches(state, slot, dci, speed, wmax) {/    if false {/' ok surfacehb hpfat v4l2 ;;
    *) bad "unknown mutant $m" ;;
    esac
done
echo "uvcmutant: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
