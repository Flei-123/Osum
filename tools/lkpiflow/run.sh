#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate lkpiflow: the flows of the linuxkpi shim (work items and interrupt threads that wait for locks) on the host, with
# the unmodified drm_modeset_lock.c of Linux. Needs the cached tarball like drmlib (tools/lkpidrm/README.md).
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh; summary_begin LKPIFLOW
. tools/lib/tmpdir.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"; trap 'rm -rf "$D"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
. compat/linuxkpi/flags.sh
. compat/linuxkpi/drmobjs.sh
BASE="sched workqueue time irq waitq task printk printk_pointer $LKPI_FLOW_SOURCES"
RT="ww_mutex workers rcu"
UNIT=drivers/gpu/drm/drm_modeset_lock.c
CASE_SECONDS=30

# Test files see the real DRM headers and the shim's own ones (shim/src).
compile_tests() {
    local c
    for c in compat/linuxkpi/flowtest/*.c; do
        "$LKPI_CC" "${LKPI_PRE_FLAGS[@]}" "${LKPI_CFLAGS[@]}" -D__KERNEL__ -include osum/kconfig_drm.h "${LKPI_TREE_FLAGS[@]}" \
            -Icompat/linuxkpi/shim/src -O1 -c "$c" -o "$1/test_$(basename "$c" .c).o" || return 1
    done
}
link() { "$LKPI_CC" -static -nostdlib -no-pie -o "$2" "$1"/*.o > "$D/ld.txt" 2>&1; }
build() {
    # shellcheck disable=SC2086 # word lists
    { lkpi_objs base "$D/obj" $BASE && lkpi_objs rt "$D/obj" $RT && lkpi_objs unit "$D/obj" $UNIT && compile_tests "$D/obj"; } \
        > "$D/cc.txt" 2>&1 || { grep -m3 -E "error|does not compile" "$D/cc.txt"; return 1; }
    link "$D/obj" "$D/flowtest" || { grep -m5 -E "undefined|multiple" "$D/ld.txt"; return 1; }
}

# run_case <binary> <case>: 0 when the case behaves as it should. A `_halts` case has to end in the trap (SIGILL, 132)
# after the report; everything else has to finish with no failed check. A hang counts as a failure.
run_case() {
    local rc
    ( ulimit -f 4096; timeout "$CASE_SECONDS" "$1" "$2" > "$D/case.txt" 2>&1 ) 2>/dev/null; rc=$?
    case "$2" in
        *_halts) [ $rc -eq 132 ] && grep -q 'lkpi: deadlock:' "$D/case.txt" && grep -q 'lkpi: BUG' "$D/case.txt" \
                     && ! grep -q ' FAIL' "$D/case.txt" ;;
        *)       [ $rc -eq 0 ] && grep -q 'failures=0' "$D/case.txt" ;;
    esac
}

# mutant <name> <file below shim/> <sed expression>: one rule broken in a copy of the shim; some case has to fail then.
mutant() {
    local name=$1 m="$D/mt" c
    if ! LKPI_SET_SHIM=compat/linuxkpi/shim lkpi_drm_mutant "$m" "$D/obj" "$2" "$3" > "$D/cc.txt" 2>&1; then
        bad "mutant $name: $(grep -m1 -E "did not apply|error" "$D/cc.txt")"; return
    fi
    link "$m/objs" "$m/flowtest" || { bad "mutant $name: does not link"; return; }
    for c in $CASES; do
        run_case "$m/flowtest" "$c" || { ok "counter-proof: mutant '$name' is caught by $c"; return; }
    done
    bad "mutant $name: every case still passes"
}

tree=$(lkpi_drm_tree "$D" 2> "$D/f.err")
[ -n "$tree" ] && [ -f "$tree/$UNIT" ] && ok "fetch: drmtree from the pinned tarball" || { bad "fetch drmtree"; cat "$D/f.err"; summary_emit "$pass" "$fail"; exit 1; }
lkpi_drm_setup drmcore compat/linuxkpi/shim "$tree" "$D/stage"
if msg=$(build); then ok "shim, flows and drm_modeset_lock.c compile and link with the tests"; else bad "build: $msg"; summary_emit "$pass" "$fail"; exit 1; fi
CASES=$("$D/flowtest" list)
for c in $CASES; do
    run_case "$D/flowtest" "$c" && ok "$c" || { bad "$c"; grep -E ' FAIL|lkpi: ' "$D/case.txt" | head -8; }
done

mutant "a flush runs every queue again" src/workqueue.c 's/(!scope->wq || scope->wq == wq)/(1)/'
mutant "work items run on the caller's stack" src/workqueue.c 's/if (lkpi_flow_start(run_item, work, work->name))/if ((run_item(work), 1))/'
mutant "a held mutex does not block" src/lock.c 's/return !lock->locked || lkpi_flow_wait(\&wait);/return !lock->locked || lkpi_flow_wait(\&wait) || 1;/'
mutant "a rwsem trylock ignores the writer" src/lock.c 's/if (sem->count < 0)/if (0)/'
mutant "a cycle of waits is not found at once" src/flow.c 's/if (closes_cycle(me) || time_after(jiffies, until))/if ((closes_cycle(me) \&\& 0) || time_after(jiffies, until))/'
mutant "waits of the module do not resume parked flows" src/sched.c 's/^\tlkpi_flows_resume();$//'
mutant "an unresolvable ww lock returns without the lock" drmrt/ww_mutex.c 's/if (ret == -EINTR)/if (0)/'
mutant "a younger ww context with locks waits" drmrt/ww_mutex.c 's/return ctx \&\& ctx->acquired \&\& holder_is_older(lock, ctx);/return ctx \&\& ctx->acquired \&\& holder_is_older(lock, ctx) \&\& 0;/'
mutant "an ordered queue runs items side by side" src/workqueue.c 's/(work->wq->max_active == 1 \&\& item->wq == work->wq)/0/'
mutant "a dropped item still counts as running" src/workqueue.c 's/lkpi_flow_on_abandon(forget_item, \&item);/(void)forget_item;/'
mutant "cancel_work_sync lets the item requeue itself" src/workqueue.c 's/if (work->canceling || lkpi_linked(\&work->entry))/if (lkpi_linked(\&work->entry))/'
mutant "an interrupt thread runs on the interrupted stack" src/irq.c 's/if (lkpi_flow_start(run_thread, slot, slot->name)) {/if ((run_thread(slot), 1)) {/'
mutant "free_irq does not wait for the thread" src/irq.c 's/if (!lkpi_flow_wait(\&wait))/if (0 \&\& !lkpi_flow_wait(\&wait))/'
mutant "the drain of a module call does nothing" src/flow.c 's/if (lkpi_flow_wait(\&parked))/if (1 || lkpi_flow_wait(\&parked))/'
summary_emit "$pass" "$fail" 38
