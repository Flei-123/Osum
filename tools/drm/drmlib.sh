#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate drmlib: Linux DRM helper libraries compiled UNMODIFIED from the hash-pinned 6.12.101 tree, run on the shim (host).
# Needs the cached tarball (/root/lkpi-src/dl612, see tools/lkpidrm/README.md).
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh; summary_begin DRMLIB
. tools/lib/tmpdir.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"; trap 'rm -rf "$D"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
cached="${LINUXKPI_CACHE:-/root/lkpi-src/dl612}/linux-6.12.101.tar.xz"
[ -z "${LINUXKPI_TARBALL:-}" ] && [ -f "$cached" ] && export LINUXKPI_TARBALL="$cached"
. compat/linuxkpi/flags.sh
UNITS=$(cat compat/linuxkpi/drmlib/units.txt)

tree=${LKPI_TREE:-$(bash compat/linuxkpi/fetch.sh drmtree "$D/f" 2>"$D/f.err")}
[ -n "$tree" ] && [ -f "$tree/drivers/gpu/drm/drm_mm.c" ] && ok "fetch: drmtree from the pinned tarball, tree sha256 verified" || { bad "fetch drmtree"; cat "$D/f.err"; summary_emit "$pass" "$fail"; exit 1; }
sed 's/3d5f7bca033d1d9f27bb1dbcc66545e60ba72e6b6fe211a1421da402e915dc61/0000000000000000000000000000000000000000000000000000000000000000/' compat/linuxkpi/sources.tsv > "$D/bad.tsv"
[ -n "${LKPI_TREE:-}" ] || { LKPI_SOURCES="$D/bad.tsv" bash compat/linuxkpi/fetch.sh drmtree "$D/f-bad" >/dev/null 2>&1; [ $? -eq 3 ] && ok "counter-proof: wrong tree hash rejected" || bad "counter-proof: wrong tree hash accepted"; }

lkpi_flags compat/linuxkpi/shim; lkpi_driver_flags drmcore
lkpi_stage_drm_headers "$tree" "$D/stage"; lkpi_tree_flags drmcore "$tree" "$D/stage"
unit_cc() { "$LKPI_CC" "${LKPI_PRE_FLAGS[@]}" "${LKPI_CFLAGS[@]}" "${LKPI_DRIVER_FLAGS[@]}" "${LKPI_TREE_FLAGS[@]}" -I"$(dirname "$1")" -I"$tree" -c "$1" -o "$2"; }

# build <dir with the unit sources> <binary>: units from <dir>, test compiled with warnings on
build() {
    local src=$1 bin=$2 u objs=()
    for u in $UNITS; do
        mkdir -p "$D/o/$(dirname "$u")"
        unit_cc "$src/$u" "$D/o/$u.o" > "$D/cc.txt" 2>&1 || { echo "unit $u: $(grep -m1 error "$D/cc.txt")"; return 1; }
        objs+=("$D/o/$u.o")
    done
    local t tests=()
    for t in compat/linuxkpi/drmlib/hosttest/*.c; do
        "$LKPI_CC" "${LKPI_PRE_FLAGS[@]}" "${LKPI_CFLAGS[@]}" -D__KERNEL__ -include osum/kconfig_drm.h "${LKPI_TREE_FLAGS[@]}" -O1 -c \
            "$t" -o "$D/test-$(basename "$t" .c).o" > "$D/cc.txt" 2>&1 || { echo "test $t: $(grep -m1 error "$D/cc.txt")"; return 1; }
        tests+=("$D/test-$(basename "$t" .c).o")
    done
    "$LKPI_CC" -static -nostdlib -no-pie -o "$bin" "${tests[@]}" "${objs[@]}" > "$D/ld.txt" 2>&1 || { echo "link: $(grep -o 'undefined reference to .*' "$D/ld.txt" | sort -u | head -8 | tr '\n' ' ')"; return 1; }
}

if msg=$(build "$tree" "$D/lib.bin"); then ok "units compile unmodified and link with the test"; else bad "build: $msg"; summary_emit "$pass" "$fail"; exit 1; fi
"$D/lib.bin" > "$D/run.txt" 2>&1; rc=$?
grep ' FAIL' "$D/run.txt"
[ $rc -eq 0 ] && ok "$(tail -1 "$D/run.txt")" || bad "host test: $(tail -1 "$D/run.txt")"
[ "$(grep -c ' ok$' "$D/run.txt")" -ge 51 ] && ok "all 51 checks ran" || bad "fewer checks ran than expected"

# mutant <name> <unit> <old> <new>: the tree is copied (only the touched file), one rule is broken in the copy, the test must notice.
mutant() {
    local name=$1 unit=$2
    rm -rf "$D/mt"; mkdir -p "$D/mt/$(dirname "$unit")"
    python3 -I - "$tree/$unit" "$D/mt/$unit" "$3" "$4" <<'PY' || { bad "mutant $name: pattern not found, the gate is stale"; return; }
import sys
src, dst, old, new = sys.argv[1:5]
text = open(src).read()
if old not in text:
    sys.exit(1)
open(dst, "w").write(text.replace(old, new, 1))
PY
    for u in $UNITS; do [ -e "$D/mt/$u" ] || { mkdir -p "$D/mt/$(dirname "$u")"; ln -s "$tree/$u" "$D/mt/$u"; }; done
    if msg=$(build "$D/mt" "$D/mt.bin"); then
        { "$D/mt.bin" > "$D/mt.out" 2>&1; } 2>/dev/null && bad "mutant $name: the test still passes" || ok "counter-proof: mutant '$name' is caught ($(grep -c FAIL "$D/mt.out") failing checks)"
    else bad "mutant $name does not build: $msg"; fi
}
mutant "drm_mm ignores the alignment" drivers/gpu/drm/drm_mm.c 'if (alignment <= 1)' 'if (1)'
mutant "drm_mm reserve skips the bounds check" drivers/gpu/drm/drm_mm.c 'if (adj_start > node->start || adj_end < end)' 'if (0)'
mutant "drm_mm forgets the hole of a removed node" drivers/gpu/drm/drm_mm.c '	add_hole(prev_node);' '	(void)prev_node;'
mutant "dma-fence never marks itself signaled" drivers/dma-buf/dma-fence.c 'if (unlikely(test_and_set_bit(DMA_FENCE_FLAG_SIGNALED_BIT,' 'if (unlikely(test_bit(DMA_FENCE_FLAG_SIGNALED_BIT,'
mutant "dma-fence reports an already run callback as pending" drivers/dma-buf/dma-fence.c 'ret = !list_empty(&cb->node);' 'ret = true;'
mutant "dma-fence accepts a callback on a signaled fence" drivers/dma-buf/dma-fence.c 'return -ENOENT;' 'return 0;'
mutant "dma-fence wait ignores the wake-up" drivers/dma-buf/dma-fence.c 'ret = schedule_timeout(ret);' 'ret = schedule_timeout(ret) * 0;'
mutant "list_sort loses stability" lib/list_sort.c 'if (cmp(priv, a, b) <= 0)' 'if (cmp(priv, a, b) < 0)'
mutant "drm_buddy never merges freed neighbours" drivers/gpu/buddy.c 'if (!gpu_buddy_block_is_free(buddy))' 'if (1)'
mutant "drm_buddy forgets to give freed space back" drivers/gpu/buddy.c 'mm->avail += gpu_buddy_block_size(mm, block);' 'mm->avail += 0;'
mutant "drm_buddy range allocation skips the accounting" drivers/gpu/buddy.c 'mm->avail -= gpu_buddy_block_size(mm, block);' 'mm->avail -= 0;'
mutant "drm_buddy miscounts the root blocks" drivers/gpu/buddy.c 'mm->n_roots = hweight64(size);' 'mm->n_roots = hweight64(size) + 1;'
mutant "drm_buddy places the right child at the wrong offset" drivers/gpu/buddy.c 'offset + (mm->chunk_size << block_order));' 'offset + (mm->chunk_size << (block_order + 1)));'
summary_emit "$pass" "$fail" 17
