#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/kernel/buildcache-test.sh -- proof for tools/kernel/buildcache.sh:
#   1. cold build (cache empty) = miss x2
#   2. warm build (same tree)   = hit x2, byte-identical image + ELF
#   3. uncached build (OSUM_BUILD_CACHE=off) is byte-identical to the cached ones
#   4. counter-proof: a changed source line gives a miss AND a different image; a changed program still hits
#   5. paranoid verify mode (OSUM_BUILD_CACHE_VERIFY=1) accepts the hit
#   6. cross-commit: another commit hash / image id still hits, the stamped image is byte-identical to an uncached build
#   7. two builds of the same tree at the same moment compile once
#   8. pruning is least-recently-used: a touched old entry survives, an untouched one goes
# Prints timings (wall seconds per build).  Heavy: 7 compiling kernel builds -- run via heavy.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/tmpdir.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  ok    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
export OSUM_BUILD_CACHE="$T/cache"
now() { date +%s.%N; }
build() { # name [env...]  -> $T/name.mb, $T/name.log, $T/name.s
    local n=$1; shift; local a b; a=$(now)
    (cd "${BUILD_DIR:-.}" && env "$@" bash tools/build-kernel.sh "$T/$n.mb" > "$T/$n.log" 2>&1); local rc=$?
    b=$(now); awk -v a="$a" -v b="$b" 'BEGIN{printf "%.1f", b-a}' > "$T/$n.s"; return $rc
}
secs() { cat "$T/$1.s"; }
hits() { grep -c "buildcache: hit" "$T/$1.log"; }
miss() { grep -c "buildcache: miss" "$T/$1.log"; }

echo "== 1. cold =="
build cold X=1 && ok "cold build ok ($(secs cold) s)" || bad "cold build failed: $(tail -3 "$T/cold.log")"
[[ $(miss cold) -eq 2 && $(hits cold) -eq 0 ]] && ok "cold: 2 misses, 0 hits" || bad "cold: miss=$(miss cold) hit=$(hits cold)"
echo "== 2. warm =="
build warm X=1 && ok "warm build ok ($(secs warm) s)" || bad "warm build failed"
[[ $(hits warm) -eq 2 && $(miss warm) -eq 0 ]] && ok "warm: 2 hits, 0 misses" || bad "warm: miss=$(miss warm) hit=$(hits warm)"
cmp -s "$T/cold.mb" "$T/warm.mb" && ok "warm image byte-identical to cold" || bad "warm image differs from cold"
cmp -s "$T/cold.mb.elf" "$T/warm.mb.elf" && ok "warm ELF byte-identical to cold" || bad "warm ELF differs from cold"
echo "== 3. uncached =="
build plain OSUM_BUILD_CACHE=off && ok "uncached build ok ($(secs plain) s)" || bad "uncached build failed"
[[ $(hits plain)$(miss plain) == 00 ]] && ok "uncached: no cache lines" || bad "uncached build touched the cache"
cmp -s "$T/cold.mb" "$T/plain.mb" && ok "uncached image byte-identical to cached" || bad "uncached image differs from cached"
cmp -s "$T/cold.mb.elf" "$T/plain.mb.elf" && ok "uncached ELF byte-identical to cached" || bad "uncached ELF differs from cached"
echo "== 4. counter-proof: source change =="
COPY=$T/tree
mkdir -p "$COPY" && link_tree . "$COPY" || bad "private tree copy failed"
export BUILD_DIR=$COPY
build ctl X=1 && ok "private-tree control build ok ($(secs ctl) s)" || bad "private-tree control build failed"
cp --remove-destination kernel/klog.fi "$COPY/kernel/klog.fi"
echo "// buildcache-test marker" >> "$COPY/kernel/klog.fi"
build chg X=1 && ok "changed-source build ok ($(secs chg) s)" || bad "changed-source build failed"
[[ $(miss chg) -eq 1 && $(hits chg) -eq 1 ]] && grep -q "buildcache: miss  kernel/kmain.fi" "$T/chg.log" && ok "changed source: kmain.fi misses, uprog.fi (does not read it) hits" || bad "changed source: miss=$(miss chg) hit=$(hits chg)"
cmp -s "$T/ctl.mb" "$T/chg.mb" && bad "changed source gave the SAME image (cache or build blind)" || ok "changed source gives a different image"
# the ratchet for "keyed by what was read": a program mutant must not recompile the kernel
cp --remove-destination kernel/user/notepad.fi "$COPY/kernel/user/notepad.fi"
echo "// buildcache-test marker" >> "$COPY/kernel/user/notepad.fi"
build prog X=1 && ok "changed-program build ok ($(secs prog) s)" || bad "changed-program build failed"
[[ $(hits prog) -eq 2 && $(miss prog) -eq 0 ]] && ok "program the kernel never reads: 2 hits, 0 misses" || bad "unread program change: miss=$(miss prog) hit=$(hits prog)"
unset BUILD_DIR
git diff --quiet -- kernel/klog.fi && ok "the shared worktree stayed untouched" || bad "kernel/klog.fi in the shared worktree changed"
echo "== 5. verify mode =="
build ver OSUM_BUILD_CACHE_VERIFY=1 && ok "verify build ok ($(secs ver) s)" || bad "verify build failed: $(tail -2 "$T/ver.log")"
[[ $(hits ver) -eq 2 ]] && ok "verify: hits accepted" || bad "verify: hit=$(hits ver)"
echo "== 6. cross-commit =="
build xc1 OSUM_BUILD_HASH=aaaa1111 IMAGE_ID=idone && ok "other hash build ok ($(secs xc1) s)" || bad "other hash build failed: $(tail -2 "$T/xc1.log")"
[[ $(hits xc1) -eq 2 && $(miss xc1) -eq 0 ]] && ok "other commit hash: 2 hits, 0 misses" || bad "other commit hash: miss=$(miss xc1) hit=$(hits xc1)"
grep -qa "osum aaaa1111" "$T/xc1.mb" && ok "image carries the new hash" || bad "image lacks the new hash"
grep -qa "idone" "$T/xc1.mb" && ok "image carries the new image id" || bad "image lacks the new image id"
grep -qa "HASHSTMP\|IMAGEID.PLACEHOLDER" "$T/xc1.mb" && bad "a stamp placeholder is left in the image" || ok "no stamp placeholder left in the image"
cmp -s "$T/cold.mb" "$T/xc1.mb" && bad "other hash gave the SAME image" || ok "other hash gives a different image"
build xc2 OSUM_BUILD_CACHE=off OSUM_BUILD_HASH=aaaa1111 IMAGE_ID=idone && ok "uncached other hash build ok ($(secs xc2) s)" || bad "uncached other hash build failed"
cmp -s "$T/xc1.mb" "$T/xc2.mb" && ok "stamped cached image byte-identical to uncached" || bad "stamped cached image differs from uncached"
cmp -s "$T/xc1.mb.elf" "$T/xc2.mb.elf" && ok "stamped cached ELF byte-identical to uncached" || bad "stamped cached ELF differs from uncached"
echo "== 7. two builds at once =="
build two1 OSUM_BUILD_CACHE="$T/cache2" & P1=$!
build two2 OSUM_BUILD_CACHE="$T/cache2" & P2=$!
wait "$P1" && wait "$P2" && ok "both builds ok ($(secs two1) s, $(secs two2) s)" || bad "a parallel build failed"
[[ $(( $(miss two1) + $(miss two2) )) -eq 2 && $(( $(hits two1) + $(hits two2) )) -eq 2 ]] && ok "one compile for both: 2 misses, 2 hits" \
    || bad "parallel builds: miss=$(miss two1)+$(miss two2) hit=$(hits two1)+$(hits two2)"
cmp -s "$T/two1.mb" "$T/two2.mb" && ok "both images are identical" || bad "the images of the parallel builds differ"
echo "== 8. LRU pruning =="
P=$T/prune; mkdir -p "$P"
for n in old keep drop drop2; do head -c 1048576 /dev/zero > "$P/$n.o"; done
touch -d '4 days ago' "$P/old.o"; touch -d '3 days ago' "$P/drop2.o"; touch -d '2 days ago' "$P/drop.o"; touch -d '1 day ago' "$P/keep.o"
touch "$P/old.o"
ROOT=$PWD . tools/kernel/buildcache.sh
OSUM_BUILD_CACHE_MAX_MB=3 bc_prune "$P"
[[ -f $P/old.o && -f $P/keep.o && ! -f $P/drop.o && ! -f $P/drop2.o ]] && ok "prune dropped the least recently used entries only" || bad "prune order wrong: $(ls "$P" | tr '\n' ' ')"
echo
echo "TIMES: cold=$(secs cold)s warm=$(secs warm)s uncached=$(secs plain)s"
echo "BUILDCACHE: $pass passed, $fail failed"
[[ $fail -eq 0 ]]
