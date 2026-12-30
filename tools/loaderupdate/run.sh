#!/bin/bash
# loaderupdate gate: a boot loader update can always be undone (r1987).
# QEMU + OVMF. LU_SECS="2 3 4 5" picks sections (1 = build always runs).
# OLD_REF = the tree used for the old loader and the old ota in the counter-proofs.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
export FIRNLIB="$PWD/lib"
. tools/lib/brand-env.sh
. tools/lib/firnenv.sh
. tools/bootentry/lib.sh
. tools/bootloader/lib.sh
OLD_REF=${OLD_REF:-$OSB_PRE_PROBATION_REF}
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
gleich() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1: '$2', expected '$3'"; fi; }
want() { [ -z "${LU_SECS:-}" ] && return 0; case " $LU_SECS " in *" $1 "*) return 0 ;; esac; return 1; }
# LU_DIR=<dir> keeps and reuses a work directory (debugging single cases)
if [ -n "${LU_DIR:-}" ]; then D=$LU_DIR; mkdir -p "$D"
else D=$(mktemp -d "${TMPDIR:-/tmp}/loaderupdate.XXXXXX"); trap 'rm -rf "$D"' EXIT; fi
. tools/lib/oldtree.sh
. tools/loaderupdate/fixtures.sh
. tools/loaderupdate/chain.sh
. tools/loaderupdate/system.sh
. tools/loaderupdate/powercut.sh

echo "== 1. build (work dir $D) =="
lu_old_tree "$OLD_REF" && lu_loaders && be_build_fakes "$D" || { echo "LOADERUPDATE: loader build failed"; cat "$D"/*.log; exit 1; }
ok "loaders built (installed, next, legacy from $OLD_REF, broken stubs)"
want 2 && lu_chain_cases
if want 3 || want 4 || want 5; then
    lu_build_old_ota && lu_install || { echo "LOADERUPDATE: system build or install failed"; exit 1; }
    ok "system installed"
    want 3 && lu_system_cases
    want 4 && lu_powercut_cases
    want 5 && lu_counter_proofs
fi
echo "LOADERUPDATE: $pass passed, $fail failed"
[ "$fail" = 0 ]
