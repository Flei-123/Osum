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
sed 's/7121a0b344e8ae4279371979b80934ad4f07b802a0d6b99e097a8f5042badae8/0000000000000000000000000000000000000000000000000000000000000000/' compat/linuxkpi/sources.tsv > "$D/bad.tsv"
[ -n "${LKPI_TREE:-}" ] || { LKPI_SOURCES="$D/bad.tsv" bash compat/linuxkpi/fetch.sh drmtree "$D/f-bad" >/dev/null 2>&1; [ $? -eq 3 ] && ok "counter-proof: wrong tree hash rejected" || bad "counter-proof: wrong tree hash accepted"; }

lkpi_flags compat/linuxkpi/shim; lkpi_driver_flags drmcore
lkpi_stage_drm_headers "$tree" "$D/stage"; lkpi_tree_flags drmcore "$tree" "$D/stage"
unit_cc() { "$LKPI_CC" "${LKPI_PRE_FLAGS[@]}" "${LKPI_CFLAGS[@]}" "${LKPI_DRIVER_FLAGS[@]}" "${LKPI_TREE_FLAGS[@]}" -I"$(dirname "$1")" -I"$tree/lib" -I"$tree" -c "$1" -o "$2"; }

# build <dir with the unit sources> <binary>: units from <dir>, test compiled with warnings on
build() {
    local src=$1 bin=$2 u objs=()
    for u in $UNITS; do
        mkdir -p "$D/o/$(dirname "$u")"
        unit_cc "$src/$u" "$D/o/$u.o" > "$D/cc.txt" 2>&1 || { echo "unit $u: $(grep -m1 error "$D/cc.txt")"; return 1; }
        objs+=("$D/o/$u.o")
    done
    local rt rt_src="${RT_SRC:-compat/linuxkpi/shim/drmrt}"
    for rt in $LKPI_DRM_RT_UNITS; do
        "$LKPI_CC" "${LKPI_PRE_FLAGS[@]}" "${LKPI_CFLAGS[@]}" "${LKPI_DRM_RT_FLAGS[@]}" "${LKPI_TREE_FLAGS[@]}" -O1 -c "$rt_src/$rt.c" -o "$D/rt-$rt.o" > "$D/cc.txt" 2>&1 || { echo "runtime $rt: $(grep -m1 error "$D/cc.txt")"; return 1; }
        objs+=("$D/rt-$rt.o")
    done
    for rt in $LKPI_DRM_RT_SHARED; do
        "$LKPI_CC" "${LKPI_PRE_FLAGS[@]}" "${LKPI_CFLAGS[@]}" "${LKPI_DRM_RT_FLAGS[@]}" "${LKPI_TREE_FLAGS[@]}" -O1 -c "compat/linuxkpi/shim/src/$rt.c" -o "$D/rt-$rt.o" > "$D/cc.txt" 2>&1 || { echo "runtime $rt: $(grep -m1 error "$D/cc.txt")"; return 1; }
        objs+=("$D/rt-$rt.o")
    done
    local t tests=()
    for t in compat/linuxkpi/drmlib/hosttest/*.c; do
        "$LKPI_CC" "${LKPI_PRE_FLAGS[@]}" "${LKPI_CFLAGS[@]}" -D__KERNEL__ -include osum/kconfig_drm.h "${LKPI_TREE_FLAGS[@]}" \
            -Wno-error=implicit-function-declaration -O1 -c \
            "$t" -o "$D/test-$(basename "$t" .c).o" > "$D/cc.txt" 2>&1 || { echo "test $t: $(grep -m1 error "$D/cc.txt")"; return 1; }
        tests+=("$D/test-$(basename "$t" .c).o")
    done
    "$LKPI_CC" -static -nostdlib -no-pie -o "$bin" "${tests[@]}" "${objs[@]}" > "$D/ld.txt" 2>&1 || { echo "link: $(grep -o -E '(undefined reference|multiple definition) (to|of) .*' "$D/ld.txt" | sort -u | head -8 | tr '\n' ' ')"; return 1; }
}

if msg=$(build "$tree" "$D/lib.bin"); then ok "units compile unmodified and link with the test"; else bad "build: $msg"; summary_emit "$pass" "$fail"; exit 1; fi
"$D/lib.bin" > "$D/run.txt" 2>&1; rc=$?
grep ' FAIL' "$D/run.txt"
[ $rc -eq 0 ] && ok "$(tail -1 "$D/run.txt")" || bad "host test: $(tail -1 "$D/run.txt")"
[ "$(grep -c ' ok$' "$D/run.txt")" -ge 268 ] && ok "all 268 checks ran" || bad "fewer checks ran than expected"

# patch_file <src> <dst> <old> <new>: dst = src with the first <old> replaced; fails when <old> is not there (the gate is stale).
patch_file() {
    python3 -I - "$@" <<'PY'
import sys
src, dst, old, new = sys.argv[1:5]
text = open(src).read()
if old not in text:
    sys.exit(1)
open(dst, "w").write(text.replace(old, new, 1))
PY
}

# verdict <name> <build function result>: the mutated build must compile and the test must go red.
verdict() {
    local name=$1 bin=$2
    # A broken rule can also make the code under test spin (a lock that never frees): bounded time and output, a hang counts as caught.
    ( ulimit -f 4096; timeout 20 "$bin" > "$D/mt.out" 2>&1 ) 2>/dev/null && bad "mutant $name: the test still passes" || ok "counter-proof: mutant '$name' is caught ($(grep -c FAIL "$D/mt.out") failing checks)"
}

# mutant <name> <unit> <old> <new>: the tree is copied (only the touched file), one rule is broken in the copy, the test must notice.
mutant() {
    local name=$1 unit=$2
    rm -rf "$D/mt"; mkdir -p "$D/mt/$(dirname "$unit")"
    patch_file "$tree/$unit" "$D/mt/$unit" "$3" "$4" || { bad "mutant $name: pattern not found, the gate is stale"; return; }
    for u in $UNITS; do [ -e "$D/mt/$u" ] || { mkdir -p "$D/mt/$(dirname "$u")"; ln -s "$tree/$u" "$D/mt/$u"; }; done
    if msg=$(build "$D/mt" "$D/mt.bin"); then verdict "$name" "$D/mt.bin"; else bad "mutant $name does not build: $msg"; fi
}

# rt_mutant <name> <file of shim/drmrt> <old> <new>: the same for our own runtime, against the unmodified tree units.
rt_mutant() {
    local name=$1 file=$2
    rm -rf "$D/mt-rt"; cp -r compat/linuxkpi/shim/drmrt "$D/mt-rt"
    patch_file "compat/linuxkpi/shim/drmrt/$file" "$D/mt-rt/$file" "$3" "$4" || { bad "mutant $name: pattern not found, the gate is stale"; return; }
    if msg=$(RT_SRC="$D/mt-rt" build "$tree" "$D/mt.bin"); then verdict "$name" "$D/mt.bin"; else bad "mutant $name does not build: $msg"; fi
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
mutant "dma-resv counts a pending fence of a weaker usage" drivers/dma-buf/dma-resv.c 'cursor->usage >= cursor->fence_usage)' '1)'
mutant "dma-resv replaces fences of other contexts" drivers/dma-buf/dma-resv.c 'if ((old->context == fence->context && old_usage >= usage &&' 'if ((1 && old_usage >= usage &&'
mutant "dma-resv replaces a stronger usage with a weaker one" drivers/dma-buf/dma-resv.c 'old_usage >= usage &&' '1 &&'
mutant "drm_exec forgets the contended object" drivers/gpu/drm/drm_exec.c 'exec->contended = obj;
		return -EDEADLK;' 'exec->contended = NULL;
		return -EDEADLK;'
mutant "drm_exec refuses duplicates it was told to ignore" drivers/gpu/drm/drm_exec.c 'if (unlikely(ret == -EALREADY) &&' 'if (0 &&'
mutant "xarray reports no mark" lib/xarray.c 'return node_get_mark(xas->xa_node, xas->xa_offset, mark);' 'return false;'
mutant "xarray loses the entry count of a node" lib/xarray.c 'node->count += count;' 'node->count += 0;'
mutant "fence array counts every member in any-mode" drivers/dma-buf/dma-fence-array.c 'signal_on_any ? 1 : num_fences' 'num_fences'
mutant "fence chain ignores an unsignaled fence" drivers/dma-buf/dma-fence-chain.c 'if (!dma_fence_is_signaled(f)) {' 'if (0) {'
rt_mutant "ww_mutex lets a younger context with locks wait" ww_mutex.c 'if (ctx && ctx->acquired && holder_is_older(lock, ctx))' 'if (ctx && ctx->acquired && holder_is_older(lock, ctx) && 0)'
rt_mutant "ww_mutex does not count the locks of a context" ww_mutex.c 'ctx->acquired++;' '(void)ctx;'
rt_mutant "ww_mutex accepts the same context twice" ww_mutex.c 'if (ctx && lock->ctx == ctx)' 'if (0)'
mutant "radix-tree rcu free leaks nodes" lib/radix-tree.c 'kmem_cache_free(radix_tree_node_cachep, node);' '(void)node;'
mutant "idr_destroy leaks tree nodes" lib/radix-tree.c 'radix_tree_free_nodes(node);' '(void)node;'
rt_mutant "gem delete forgets funcs->close" gem.c 'obj->funcs->close(obj, file_priv);' '(void)file_priv;'
rt_mutant "gem handle holds no object reference" gem.c 'if (obj->handle_count++ == 0)' 'if (obj->handle_count++ == 99)'
rt_mutant "gem mmap offset ignores the core" gem.c 'set_core_offset(obj, offset, size);' 'set_core_offset(obj, 0, size);'
rt_mutant "gem release leaks the core buffer" gem.c 'lkpi_gem_put(gone->core);' '(void)gone;'
rt_mutant "gem lookup takes no reference" gem.c 'if (obj)
		drm_gem_object_get(obj);' 'if (obj)
		(void)obj;'
rt_mutant "gem delete leaves the handle's reference" gem.c '	release_handle(obj, filp);' '	if (0)
		release_handle(obj, filp);'
rt_mutant "gem failed open keeps the handle reference" gem.c 'err_unref:
	drm_gem_object_handle_put_unlocked(obj);' 'err_unref:
	(void)obj;'
rt_mutant "gem object_init skips the core buffer" gem.c 'rc = lkpi_gem_create(bridge, bridge_client, size, LKPI_GEM_PLACE_SYSTEM, &core);' 'rc = lkpi_gem_create(bridge, bridge_client, size + PAGE_SIZE, LKPI_GEM_PLACE_SYSTEM, &core);'
rt_mutant "gem dumb_map_offset keeps its lookup reference" gem.c '	drm_gem_object_put(obj);
	return ret;' '	return ret;'
rt_mutant "bitmap_weight counts the bit at nbits" bitmap.c 'count += !!(src[BIT_WORD(bit)] & BIT_MASK(bit));' 'count += !!(src[BIT_WORD(bit)] & BIT_MASK(bit)) + (bit + 1 == nbits && !!(src[BIT_WORD(nbits)] & BIT_MASK(nbits)));'
rt_mutant "bitmap_andnot keeps the bits of the second set" bitmap.c '&& !(src2[BIT_WORD(bit)] & BIT_MASK(bit));' '&& (src2[BIT_WORD(bit)] & BIT_MASK(bit));'
rt_mutant "bitmap_shift_right ignores the shift" bitmap.c '(src[BIT_WORD(bit + shift)] & BIT_MASK(bit + shift));' '(src[BIT_WORD(bit)] & BIT_MASK(bit));'
rt_mutant "bitmap_find_free_region hands out regions without marking them" bitmap.c '			bitmap[BIT_WORD(bit)] |= BIT_MASK(bit);
		return pos;' '			(void)bit;
		return pos;'
rt_mutant "notifier chain puts equal priorities in reverse order" notifier.c '(*link)->priority >= nb->priority' '(*link)->priority > nb->priority'
rt_mutant "notifier chain ignores NOTIFY_STOP" notifier.c 'if (ret & NOTIFY_STOP_MASK)' 'if (0)'
rt_mutant "kstrtoull wraps instead of -ERANGE" strlib.c 'if (value > (~0ULL - digit) / base)' 'if (0)'
rt_mutant "kstrtoll refuses LLONG_MIN" strlib.c 'if (magnitude > 1ULL << 63)' 'if (magnitude >= 1ULL << 63)'
rt_mutant "kstrtobool does not know off" strlib.c "s[1] == 'f' || s[1] == 'F'" "s[1] == 'x'"
rt_mutant "strlcat reports the truncated length" strlib.c 'return dst_len + strlen(src);' 'return dst_len + src_len;'
rt_mutant "strsep leaves the cursor after the last token" strlib.c '	*stringp = NULL;
	return start;' '	*stringp = start;
	return start;'
rt_mutant "memset32 writes one word too many" strlib.c 'size_t i;

	for (i = 0; i < count; i++)
		dst[i] = value;' 'size_t i;

	for (i = 0; i <= count; i++)
		dst[i] = value;'
rt_mutant "copy_from_user leaves the destination dirty on a refused range" uaccess.c '		memset(to, 0, n);
		return n;' '		return n;'
rt_mutant "access_ok accepts a range that wraps around" uaccess.c 'return start && start + size > start;' 'return start != 0;'
rt_mutant "copy_to_user reports a copy that worked as failed" uaccess.c '	memcpy((void *)to, from, n);
	return 0;' '	memcpy((void *)to, from, n);
	return 1;'
rt_mutant "memdup_user_nul copies one byte too few" uaccess.c 'if (copy_from_user(p, src, len)) {' 'if (copy_from_user(p, src, len - 1)) {'
rt_mutant "kstrtobool_from_user ignores a failed copy" uaccess.c '	if (copy_from_user(buf, s, count))
		return -EFAULT;' '	copy_from_user(buf, s, count);'
rt_mutant "kstrtoint_from_user ignores a failed copy" uaccess.c '	if (copy_from_user(buf, s, count))
		return -EFAULT;
	buf[count] = '"'"'\0'"'"';
	return kstrtoint' '	copy_from_user(buf, s, count);
	buf[count] = '"'"'\0'"'"';
	return kstrtoint'
rt_mutant "i2c retries one time too few" i2c.c 'attempt <= adap->retries' 'attempt < adap->retries'
rt_mutant "i2c_transfer does not take the bus lock" i2c.c 'i2c_lock_bus(adap, I2C_LOCK_SEGMENT);' '(void)adap;'
rt_mutant "i2c ignores max_write_len" i2c.c 'if (max_len && msgs[i].len > max_len)' 'if (0 && max_len && msgs[i].len > max_len)'
rt_mutant "i2c numbering accepts a taken number" i2c.c '	if (find_adapter(adap->nr))
		return -EBUSY;' '	if (0)
		return -EBUSY;'
rt_mutant "i2c_del_adapter leaves the adapter registered" i2c.c 'list_del_init(&adap->list);' '(void)adap;'
rt_mutant "synchronize_rcu does not count the grace period" rcu.c 'grace_periods_done++;' '(void)grace_periods_done;'
rt_mutant "poll_state_synchronize_rcu accepts an unfinished cookie" rcu.c 'return grace_periods_done >= cookie;' 'return grace_periods_done + 1 >= cookie;'
rt_mutant "cond_synchronize_rcu never waits" rcu.c 'if (!poll_state_synchronize_rcu(cookie))' 'if (0)'
summary_emit "$pass" "$fail" 67
