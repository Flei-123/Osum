#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate lkpii915leak: 1000 client lifetimes on i915 leave the module heap as full as before. A lifetime opens the render node,
# creates a context, a buffer and a dma-buf, submits a draw and closes; the "crash" kind destroys nothing itself. Host only,
# on a fake GPU that completes every request (hosttest/fake_gpu.sh). Counter-proof: a shim that forgets to release a closed
# file must turn every kind red.
# Env: LEAK_KEEP=<dir> (keep the logs).
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
firnenv_need_firnc1
. tools/lib/summary.sh; summary_begin LKPII915LEAK
. tools/lib/tmpdir.sh
. compat/linuxkpi/flags.sh
. compat/linuxkpi/drmobjs.sh
. compat/linuxkpi/hosttest/fake_gpu.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"; trap 'rm -rf "$D"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
fin() { [ -z "${LEAK_KEEP:-}" ] || { mkdir -p "$LEAK_KEEP" && cp "$D"/r-*.txt "$LEAK_KEEP"/ 2>/dev/null; }; summary_emit "$pass" "$fail" 7; exit $?; }
SHIM=compat/linuxkpi/shim
KINDS="open context buffer draw crash"
RUN_LIMIT=900

export LKPI_TREE; LKPI_TREE=$(lkpi_drm_tree "$D" 2> "$D/fetch.txt") || { bad "fetch drmtree"; tail -3 "$D/fetch.txt"; fin; }
LKPI_TEST_PCI_ID=0x8086,0x5916,0x030000 LKPI_BASE_OBJS="$D/base" LKPI_DRV_OBJS="$D/drv" bash compat/linuxkpi/build.sh "$D/m" i915 \
	> "$D/build.txt" 2>&1 || { bad "build"; tail -5 "$D/build.txt"; fin; }
lkpi_drm_setup i915 "$SHIM" "$LKPI_TREE" "$D/stage"
lkpi_fake_gpu_driver "$LKPI_TREE" "$D/drv" "$D/fake.o" "$D/fake" > "$D/fake.txt" 2>&1 &&
	lkpi_link_harness "$D/m/linuxkpi.o" "$D/fake.o" "$D/harness" > "$D/hc.txt" 2>&1 || { bad "fake gpu harness"; tail -5 "$D/fake.txt" "$D/hc.txt"; fin; }

timeout $RUN_LIMIT "$D/harness" ok leak > "$D/r-leak.txt" 2>&1
for kind in $KINDS; do
	line=$(grep -a "^harness: leak $kind " "$D/r-leak.txt")
	case "$line" in
		"harness: leak $kind ok "*) ok "${line#harness: }" ;;
		*) bad "${line:-leak $kind: no result}" ;;
	esac
done
grep -qa "arenas exhausted\|no frames" "$D/r-leak.txt" && bad "the heap ran out" || ok "the heap never ran out"

mutant=$D/mutant
lkpi_drm_mutant "$mutant" "$D/base" drmrt/file_ops.c 's/^\t\tfput(file);$/\t\t(void)file;/' > "$D/mutant.txt" 2>&1 &&
	lkpi_drm_link_base "$mutant/objs" "$mutant/linuxkpi.o" &&
	lkpi_link_harness "$mutant/linuxkpi.o" "$D/fake.o" "$mutant/harness" >> "$D/mutant.txt" 2>&1 || { bad "leaking shim does not build"; tail -5 "$D/mutant.txt"; fin; }
timeout $RUN_LIMIT "$mutant/harness" ok leak > "$D/r-mutant.txt" 2>&1
grep -qa "^harness: leak open FAIL " "$D/r-mutant.txt" && ! grep -qa "^harness: leak [a-z]* ok " "$D/r-mutant.txt" &&
	ok "counter-proof: a shim that keeps closed files is caught" || bad "counter-proof: the leaking shim passed"
fin
