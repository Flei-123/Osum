#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
. tools/lib/tmpdir.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"
fin() { [ -n "${LKPI_KEEP:-}" ] && cp "$D"/r-*.txt "$LKPI_KEEP"/ 2>/dev/null; echo "LINUXKPI-HOST: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit $?; }
. compat/linuxkpi/flags.sh
CC="$LKPI_CC"
INC=compat/linuxkpi/shim/include
HDR=$INC/osum/osum_if.h
B="$D/b"
bash compat/linuxkpi/build.sh "$B" > "$D/build.txt" 2>&1 && ok "shim and driver build, closure ok, modules signed" || { bad "build"; tail -5 "$D/build.txt"; fin; }
link_harness() {
    objcopy --redefine-sym module_init=shim_module_init --redefine-sym module_exit=shim_module_exit "$1" "$3.kpi.o"
    "$CC" -O1 -ffreestanding -fno-builtin -nostdlib -static -no-pie -fno-pic -fno-stack-protector -Wall -Wextra -Werror "-I$INC" \
        compat/linuxkpi/hosttest/harness.c "$3.kpi.o" "$D/h_drv.o" -o "$2" > "$D/hc.txt" 2>&1
}
objcopy --redefine-sym module_init=driver_module_init --redefine-sym module_exit=driver_module_exit "$B/bochs_drv.o" "$D/h_drv.o"
link_harness "$B/linuxkpi.o" "$D/harness" "$D/h_main" && ok "harness links against the unmodified shim and driver objects" || { bad "harness build"; tail -5 "$D/hc.txt"; fin; }
for v in ok rev1 badid bar0small bar0min badvendor abi2; do timeout 60 "$D/harness" $v > "$D/r-$v.txt" 2>&1; done
GOOD="xres=1024 yres=768 bpp=32 enable=65 vwidth=1024 vheight=4096 xoff=0 yoff=0"
NONE="xres=0 yres=0 bpp=0 enable=0 vwidth=0 vheight=0 xoff=0 yoff=0"
has "$D/r-ok.txt" "harness: result ok shim_rc=0 drv_rc=0 $GOOD endian=1 cmd=3 pixbad=0 guard=0 found=1 modeset=1 denied=0" "ok: 1024x768 modeset, registers, pixels, endianness"
has "$D/r-ok.txt" "harness: exit ok open=0 freedenied=0" "ok: every frame returned after both exits"
has "$D/r-rev1.txt" "endian=0 cmd=3 pixbad=0" "rev1: no qemu-ext endian write on revision 1"
has "$D/r-badid.txt" "harness: result badid shim_rc=0 drv_rc=-19 $NONE endian=0 cmd=3 pixbad=-1 guard=0 found=0 modeset=0 denied=0" "badid: probe refused, no mode set"
has "$D/r-bar0small.txt" "harness: result bar0small shim_rc=0 drv_rc=-12 $NONE" "bar0small: 2 MiB BAR refused by the driver"
has "$D/r-bar0min.txt" "xres=800 yres=600 bpp=32 enable=65" "bar0min: 4 MiB BAR gets 800x600, never 1024x768"
has "$D/r-bar0min.txt" "pixbad=0 guard=0 found=1 modeset=0" "bar0min: pixels right, nothing written beyond the BAR"
has "$D/r-badvendor.txt" "harness: result badvendor shim_rc=0 drv_rc=-19 $NONE" "badvendor: no matching device, no mode set"
has "$D/r-abi2.txt" "harness: result abi2 shim_rc=-38 drv_rc=-38 $NONE" "abi2: both modules refuse a foreign kernel ABI"
has "$D/r-ok.txt" "harness: kms ok registered=1 ready=1 w=1024 h=768 full=1 fullbad=0 small=1 smallbad=0" "ok: kms backend registered, scanout copies shm rows into VRAM (full + clipped)"
has "$D/r-ok.txt" "harness: kms-exit ok registered=0" "ok: kms backend unregistered on driver exit"
has "$D/r-ok.txt" "lkpi: kms op stack aligned=1" "ok: kms ops entered with a 16-byte aligned stack"
has "$D/r-badid.txt" "harness: kms badid registered=0" "badid: no kms backend without a device"
for v in badid bar0small badvendor abi2; do has "$D/r-$v.txt" "open=0 freedenied=0" "$v: no frame left after exit"; done
has "$D/r-ok.txt" "harness: memtype ok wc=1 wcmap=1 wb=1 protwc=111 protuc=127 mtrr=0" "ok: ioremap_wc/ioremap_cache reach k_ioremap_attr once per type, pgprot_* set the PAT cache bits, no MTRR"
cl() { python3 -I compat/linuxkpi/closure.py --header "${3:-$HDR}" --ksym kernel/lib/ksym.fi "${1:-$B/linuxkpi.o}" "${2:-$B/bochs_drv.o}" > "$D/c.txt" 2>&1; }
mutant() { local rc=$? name=$1 want=$2; if [ "$rc" -ne 0 ] && grep -qF -- "$want" "$D/c.txt"; then ok "closure mutant $name rejected"; else bad "closure mutant $name not rejected"; fi; }
cl; [ $? -eq 0 ] && ok "closure baseline accepted" || bad "closure baseline"
objcopy --redefine-sym drm_dev_put=drm_dev_put_gone "$B/bochs_drv.o" "$D/m1.o"; cl "" "$D/m1.o"; mutant missing-driver-symbol "undefined symbol drm_dev_put_gone"
objcopy --redefine-sym k_puts=k_puts_gone "$B/linuxkpi.o" "$D/m2.o"; cl "$D/m2.o"; mutant missing-kernel-symbol "undefined symbol k_puts_gone"
args=(); for i in $(seq 1 55); do args+=(--add-section ".lkx$i=/dev/null"); done
objcopy "${args[@]}" "$B/linuxkpi.o" "$D/m3.o"; cl "$D/m3.o"; mutant too-many-sections "loader limit 64"
long=$(printf 'x%.0s' $(seq 1 70))
objcopy --redefine-sym "lkpi_heap_release=$long" "$B/linuxkpi.o" "$D/m4.o"; cl "$D/m4.o"; mutant long-export-name "export name longer than 63"
sed 's/k_frames_free/k_frames_gone/g' "$HDR" > "$D/bad_if.h"; cl "" "" "$D/bad_if.h"; mutant kernel-symbol-not-in-ksym "k_frames_gone is not in the kernel symbol table"
shim_mutant() {
    local name=$1 file=$2 expr=$3 variant=$4 good=$5 m="$D/sm-$1" n objs=()
    rm -rf "$m"; cp -r compat/linuxkpi/shim "$m"
    sed -i "$expr" "$m/src/$file"
    if cmp -s "$m/src/$file" "compat/linuxkpi/shim/src/$file"; then bad "shim mutant $name did not apply"; return; fi
    lkpi_flags "$m"
    for n in $LKPI_SHIM_SOURCES; do
        "$CC" "${LKPI_CFLAGS[@]}" -c "$m/src/$n.c" -o "$m/$n.o" > "$D/sm.txt" 2>&1 || { bad "shim mutant $name does not compile"; tail -3 "$D/sm.txt"; return; }
        objs+=("$m/$n.o")
    done
    ld -r -o "$m/kpi.o" "${objs[@]}"
    link_harness "$m/kpi.o" "$m/harness" "$m/h" || { bad "shim mutant $name does not link"; tail -3 "$D/hc.txt"; return; }
    timeout 60 "$m/harness" "$variant" > "$m/r.txt" 2>&1
    grep -qF -- "$good" "$m/r.txt" && bad "shim mutant $name still passes the harness" || ok "shim mutant $name caught by the harness"
}
shim_mutant broken-paint drm_fbdev.c 's/color = x < fb->width \/ 2 ? COLOR_TL : COLOR_TR;/color = x < fb->width \/ 2 ? COLOR_TR : COLOR_TL;/' ok "pixbad=0 guard=0 found=1 modeset=1"
shim_mutant broken-scanout-copy drm_backend.c 's/cols \* BYTES_PER_PIXEL))/cols))/' ok "fullbad=0 small=1 smallbad=0"
shim_mutant backend-not-registered drm_core.c 's/^\tlkpi_backend_register(dev);//' ok "harness: kms ok registered=1"
shim_mutant backend-left-registered drm_core.c 's/^\tlkpi_backend_unregister(dev);//' ok "harness: kms-exit ok registered=0"
shim_mutant removed-abi-check-init shim_main.c 's/k_abi() != OSUM_ABI/0/' abi2 "shim_rc=-38"
shim_mutant removed-abi-check-probe pci.c 's/k_abi() != OSUM_ABI/0/' abi2 "drv_rc=-38"
shim_mutant ioremap-attr-dropped resource.c 's/return ioremap_attr(phys, size, OSUM_IOREMAP_WC);/return ioremap_attr(phys, size, OSUM_IOREMAP_UC);/' ok "harness: memtype ok wc=1 wcmap=1"
shim_mutant ioremap-cache-ignores-attr resource.c 's/if (m->attr == attr \&\& phys/if (phys/' ok "harness: memtype ok wc=1 wcmap=1"
shim_mutant pgprot-wc-uncached memtype.c 's/with_cache_bits(prot, LKPI_PGPROT_WC)/with_cache_bits(prot, LKPI_PGPROT_UC)/' ok "protwc=111"
shim_mutant heap-release-leak heap.c 's/^\t\tk_frames_free(arenas\[i\].base, arenas\[i\].frames);/\t\t(void)i;/' ok "harness: exit ok open=0 freedenied=0"
# Header inlines (list splice/rotate, atomic64, vma/mm helpers): the check passes on the real headers, every mutant must fail it.
inline_check() { # include-dir out -> exit code of the check binary
    "$CC" -O1 -ffreestanding -fno-builtin -nostdlib -static -no-pie -fno-pic -fno-stack-protector -Wall -Wextra -Werror \
        -Wno-unused-parameter "-I$1" compat/linuxkpi/hosttest/inlines.c -o "$2" > "$D/ic.txt" 2>&1 || return 2
    timeout 10 "$2" > /dev/null
}
inline_check "$INC" "$D/inl" && ok "header inlines: list_splice/list_rotate_to_front, atomic64, vma/min_not_zero/nsecs_to_jiffies, resource/clamp/min_array, string helpers, dec_and_lock" || bad "header inlines check"
inline_mutant() { # name header sed-expression
    local m="$D/im-$1"; rm -rf "$m"; cp -r "$INC" "$m"; sed -i "$3" "$m/$2"
    if cmp -s "$m/$2" "$INC/$2"; then bad "inline mutant $1 did not apply"; return; fi
    inline_check "$m" "$m/t"; [ $? -eq 1 ] && ok "inline mutant $1 caught" || bad "inline mutant $1 not caught"
}
inline_mutant splice-wrong-end linux/list.h 's/\thead->next = list->next;/\thead->next = list->prev;/'
inline_mutant rotate-wrong-side linux/list.h 's/{ list_move_tail(head, list); }/{ list_move(head, list); }/'
inline_mutant atomic64-sub-adds linux/atomic.h 's/__atomic_sub_fetch(&(v)->counter, (i)/__atomic_add_fetch(\&(v)->counter, (i)/'
inline_mutant cow-ignores-shared linux/mm.h 's/(flags \& (VM_SHARED | VM_MAYWRITE)) == VM_MAYWRITE/(flags \& VM_MAYWRITE) == VM_MAYWRITE/'
inline_mutant bitmap-set-clears linux/bitops.h 's/map\[BIT_WORD(start)\] |= BIT_MASK(start);/map[BIT_WORD(start)] \&= ~BIT_MASK(start);/'
inline_mutant rwsem-trylock-ignores-writer linux/mutex.h 's/if (sem->count < 0)/if (0)/'
inline_mutant sema-trylock-inverted linux/semaphore.h 's/if (sem->count == 0)/if (sem->count != 0)/'
inline_mutant resource-contains-ignores-type linux/io.h 's/if (resource_type(r1) != resource_type(r2))/if (0)/'
inline_mutant clamp-val-no-upper-bound linux/kernel.h 's/#define clamp_val(val, lo, hi) clamp_t(typeof(val), val, lo, hi)/#define clamp_val(val, lo, hi) clamp_t(typeof(val), val, lo, lo)/'
inline_mutant min-array-takes-max linux/kernel.h 's/__element = min(__element, __array\[__len\]);/__element = max(__element, __array[__len]);/'
inline_mutant refcount-not-one-inverted linux/refcount.h 's/{ return atomic_add_unless(&r->refs, -1, 1); }/{ return !atomic_add_unless(\&r->refs, -1, 1); }/'
inline_mutant kref-put-lock-inverted linux/kref.h 's/if (!refcount_dec_and_lock(&kref->refcount, lock))/if (refcount_dec_and_lock(\&kref->refcount, lock))/'
inline_mutant atomic-dec-and-lock-inverted linux/spinlock.h 's/if (atomic_dec_and_test(atomic))/if (!atomic_dec_and_test(atomic))/'
inline_mutant strtomem-without-pad linux/string.h 's/memset((char \*)(dest) + __len, pad, __dest_len - __len);/(void)pad;/'
inline_mutant mem-is-zero-inverted linux/string.h 's/return !memchr_inv(s, 0, n);/return !!memchr_inv(s, 0, n);/'
fin
