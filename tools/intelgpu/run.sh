#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }


for m in ids regs bits mode timing edid aux snap dump flip ggtt ppat blitprobe dbuf backbuf confirm modeset flushpol flushstat engregs fwake micmd ring lrc elsp ereset engine submit blt blit blitpool ppgtt4 rcsparse vblank idsgen12 dispmap scanout nativepolicy ppgtt flipdone pace modelist outputs rcsbatch rcsrun engclass rcspool hwcursor curddb fallback spin psr psrenable pwwell cohprobe dmc comppolicy rcspool12 mocs12 pipe12 rcseu12 rcsparse12 rcs3d12 rcsstats12 rcs3dvar12 vblirq vblwatch; do
    printf 'import gpu.intel.%s\nfn main() -> i32 {\n    return 0\n}\n' "$m" > "$T/k_$m.fi"
    "$FIRNC" --profile=kernel -c "$T/k_$m.fi" -o "$T/k_$m.o" 2> "$T/k.err" \
        && ok "gpu.intel.$m compiles with --profile=kernel" \
        || { bad "gpu.intel.$m does not compile with --profile=kernel"; head -5 "$T/k.err"; }
done

"$FIRNC" tools/intelgpu/oracle.fi -o "$T/oracle" 2> "$T/o.err" \
    && ok "oracle builds" || { bad "oracle does not build"; head -10 "$T/o.err"; }

if [ -x "$T/oracle" ]; then
    "$T/oracle" > "$T/out.txt" 2>&1
    rc=$?
    nok=$(grep -c '^OK' "$T/out.txt")
    nbad=$(grep -c '^FAIL' "$T/out.txt")
    sed -n 's/^FAIL /  FAIL  oracle: /p' "$T/out.txt"
    [ "$rc" = 0 ] && ok "oracle exits 0" || bad "oracle exit code $rc"
    [ "$nbad" = 0 ] && ok "oracle: no FAIL line" || bad "oracle: $nbad FAIL lines"
    [ "$nok" -ge 150 ] && ok "oracle: $nok promises OK (>= 150)" || bad "oracle: only $nok OK (< 150)"
    pass=$((pass+nok))
fi

"$FIRNC" tools/intelgpu/phase2.fi -o "$T/phase2" 2> "$T/p2.err" \
    && ok "phase 2 oracle builds" || { bad "phase 2 oracle does not build"; head -10 "$T/p2.err"; }

if [ -x "$T/phase2" ]; then
    "$T/phase2" > "$T/out2.txt" 2>&1
    rc=$?
    nok=$(grep -c '^OK' "$T/out2.txt")
    nbad=$(grep -c '^FAIL' "$T/out2.txt")
    sed -n 's/^FAIL /  FAIL  phase2: /p' "$T/out2.txt"
    [ "$rc" = 0 ] && ok "phase 2 oracle exits 0" || bad "phase 2 oracle exit code $rc"
    [ "$nbad" = 0 ] && ok "phase 2 oracle: no FAIL line" || bad "phase 2 oracle: $nbad FAIL lines"
    [ "$nok" -ge 90 ] && ok "phase 2 oracle: $nok promises OK (>= 90)" || bad "phase 2 oracle: only $nok OK (< 90)"
    pass=$((pass+nok))
fi

"$FIRNC" tools/intelgpu/flush.fi -o "$T/flush" 2> "$T/f.err" \
    && ok "flush oracle builds" || { bad "flush oracle does not build"; head -10 "$T/f.err"; }

if [ -x "$T/flush" ]; then
    "$T/flush" > "$T/out3.txt" 2>&1
    rc=$?
    nok=$(grep -c '^OK' "$T/out3.txt")
    nbad=$(grep -c '^FAIL' "$T/out3.txt")
    sed -n 's/^FAIL /  FAIL  flush: /p' "$T/out3.txt"
    [ "$rc" = 0 ] && ok "flush oracle exits 0" || bad "flush oracle exit code $rc"
    [ "$nbad" = 0 ] && ok "flush oracle: no FAIL line" || bad "flush oracle: $nbad FAIL lines"
    [ "$nok" -ge 45 ] && ok "flush oracle: $nok promises OK (>= 45)" || bad "flush oracle: only $nok OK (< 45)"
    sed -n 's/^INFO /  INFO  /p' "$T/out3.txt"
    pass=$((pass+nok))
fi

"$FIRNC" tools/intelgpu/engine.fi -o "$T/engine" 2> "$T/e.err" \
    && ok "engine oracle builds" || { bad "engine oracle does not build"; head -10 "$T/e.err"; }

if [ -x "$T/engine" ]; then
    "$T/engine" > "$T/out4.txt" 2>&1
    rc=$?
    nok=$(grep -c '^OK' "$T/out4.txt")
    nbad=$(grep -c '^FAIL' "$T/out4.txt")
    sed -n 's/^FAIL /  FAIL  engine: /p' "$T/out4.txt"
    [ "$rc" = 0 ] && ok "engine oracle exits 0" || bad "engine oracle exit code $rc"
    [ "$nbad" = 0 ] && ok "engine oracle: no FAIL line" || bad "engine oracle: $nbad FAIL lines"
    [ "$nok" -ge 205 ] && ok "engine oracle: $nok promises OK (>= 205)" || bad "engine oracle: only $nok OK (< 205)"
    pass=$((pass+nok))
fi

run_oracle() {
    local name=$1 file=$2 min=$3 rc nok nbad
    "$FIRNC" "$file" -o "$T/$name" 2> "$T/$name.err" \
        && ok "$name oracle builds" || { bad "$name oracle does not build"; head -10 "$T/$name.err"; return; }
    "$T/$name" > "$T/$name.txt" 2>&1
    rc=$?
    nok=$(grep -c '^OK' "$T/$name.txt")
    nbad=$(grep -c '^FAIL' "$T/$name.txt")
    sed -n "s/^FAIL /  FAIL  $name: /p" "$T/$name.txt"
    [ "$rc" = 0 ] && ok "$name oracle exits 0" || bad "$name oracle exit code $rc"
    [ "$nbad" = 0 ] && ok "$name oracle: no FAIL line" || bad "$name oracle: $nbad FAIL lines"
    [ "$nok" -ge "$min" ] && ok "$name oracle: $nok promises OK (>= $min)" || bad "$name oracle: only $nok OK (< $min)"
    pass=$((pass+nok))
}

run_oracle rcs tools/intelgpu/rcs.fi 36
run_oracle vblank tools/intelgpu/vblank.fi 33
run_oracle vblirq tools/intelgpu/vblirq.fi 66
run_oracle vblwatch tools/intelgpu/vblwatch.fi 25
run_oracle ppgtt tools/intelgpu/ppgtt.fi 91
run_oracle display tools/intelgpu/display.fi 140
run_oracle rcsrun tools/intelgpu/rcsrun.fi 76
run_oracle rcsctx tools/intelgpu/rcsctx.fi 29
run_oracle rcs12ctx tools/intelgpu/rcs12ctx.fi 30
run_oracle probe tools/intelgpu/probe.fi 77
run_oracle gen12 tools/intelgpu/gen12.fi 55
run_oracle surface tools/intelgpu/surface.fi 58
run_oracle engine12 tools/intelgpu/engine12.fi 151
run_oracle rc6 tools/intelgpu/rc6.fi 24
run_oracle dmc tools/intelgpu/dmc.fi 32
run_oracle psrcaps tools/intelgpu/psrcaps.fi 9
run_oracle psrenable tools/intelgpu/psrenable.fi 37
run_oracle pwwell tools/intelgpu/pwwell.fi 19
run_oracle cursor_fallback tools/intelgpu/cursor_fallback.fi 50
run_oracle spin tools/intelgpu/spin.fi 7
run_oracle engidle tools/intelgpu/engidle.fi 20
run_oracle cohprobe tools/intelgpu/cohprobe.fi 36
run_oracle comppolicy tools/intelgpu/comppolicy.fi 32
run_oracle rcspool12 tools/intelgpu/rcspool12.fi 36
run_oracle rcsflow12 tools/intelgpu/rcsflow12.fi 24
run_oracle mocs12 tools/intelgpu/mocs12.fi 25
run_oracle pipe12 tools/intelgpu/pipe12.fi 15
run_oracle rcsparse12 tools/intelgpu/rcsparse12.fi 24
run_oracle rcs3d12 tools/intelgpu/rcs3d12.fi 19
run_oracle rcs3dvar12 tools/intelgpu/rcs3dvar12.fi 13

if python3 tools/intelgpu/kernel_order.py > "$T/order.txt" 2>&1; then
    ok "kernel order: GGTT flush, stripe guard, cursor DDB ($(grep -c '^OK' "$T/order.txt") checks incl. counter-proofs)"
else
    bad "kernel order checks failed"
    sed -n 's/^FAIL /  FAIL  order: /p' "$T/order.txt"
fi

ORACLE=tools/intelgpu/oracle.fi

mutate() {
    local name=$1 file=$2 expr=$3
    local L="$T/lib-$name"
    mkdir -p "$L/gpu/intel"
    for d in lib/*; do
        [ "$(basename "$d")" = gpu ] || ln -s "$ROOT/$d" "$L/$(basename "$d")"
    done
    for d in lib/gpu/*; do
        [ "$(basename "$d")" = intel ] || ln -s "$ROOT/$d" "$L/gpu/$(basename "$d")"
    done
    for f in lib/gpu/intel/*.fi; do
        cp "$f" "$L/gpu/intel/$(basename "$f")"
    done
    sed -i -e "$expr" "$L/gpu/intel/$file.fi"
    if cmp -s "lib/gpu/intel/$file.fi" "$L/gpu/intel/$file.fi"; then
        bad "control $name: the mutation did not change the file"
        return
    fi
    if ! FIRNLIB="$L" "$FIRNC" "$ORACLE" -o "$T/o-$name" 2>/dev/null; then
        bad "control $name: mutated oracle does not build"
        return
    fi
    local out nf rc
    out=$("$T/o-$name" 2>&1)
    rc=$?
    nf=$(printf '%s\n' "$out" | grep -c '^FAIL')
    if [ "$nf" -gt 0 ] || [ "$rc" != 0 ]; then
        ok "control $name: oracle goes red (FAIL=$nf rc=$rc)"
    else
        bad "control $name: oracle stays green on a broken lib"
    fi
}

mutate id_mask       ids    's/0x2c042cca6cec4c44/0x2c042cca6cec4c45/'
mutate id_extra      ids    's/device == KBL_EXTRA/device == 0x87c1/'
mutate id_vendor     ids    's/if vendor != VENDOR_INTEL {/if false {/'
mutate off_cdclk     regs   's/CDCLK_CTL: u64 = 0x46000/CDCLK_CTL: u64 = 0x46004/'
mutate off_link_m    regs   's/T_LINK_M1: u64 = 0x40/T_LINK_M1: u64 = 0x30/'
mutate off_htotal    regs   's/T_HTOTAL: u64 = 0x0/T_HTOTAL: u64 = 0x8/'
mutate off_aux_data  regs   's/AUX_DATA_A: u64 = 0x64014/AUX_DATA_A: u64 = 0x64018/'
mutate plus_one      timing 's/return (v \& LOW16) + 1/return (v \& LOW16)/'
mutate mn_rounding   timing 's/(link_m \* symbol_khz + link_n \/ 2) \/ link_n/(link_m * symbol_khz) \/ link_n/'
mutate mn_swapped    timing 's/(link_m \* symbol_khz + link_n \/ 2) \/ link_n/(link_n * symbol_khz + link_m \/ 2) \/ link_m/'
mutate pll_shift     timing 's/DPLL_FIELD_BITS: u64 = 6/DPLL_FIELD_BITS: u64 = 5/'
mutate tu_field      timing 's/TU_SHIFT: u64 = 25/TU_SHIFT: u64 = 24/'
mutate rate_table    timing 's/return 270000/return 270001/'
mutate refresh_unit  mode   's/KHZ_TO_MHZ_REFRESH: u64 = 1000000/KHZ_TO_MHZ_REFRESH: u64 = 100000/'
mutate edid_sum      edid   's/return (sum \& 0xff) == 0/return true/'
mutate edid_header   edid   's/if octets.ld8(p, 0) != 0 || octets.ld8(p, 7) != 0 {/if false {/'
mutate edid_fill     edid   's/if octets.ld8(p, i) != HEADER_FILL {/if false {/'
mutate edid_hact     edid   's/octets.ld8(p, d + 4) \& 0xf0) << 4)/octets.ld8(p, d + 4) \& 0xf0) << 3)/'
mutate edid_letters  edid   's/LETTER_BASE: u64 = 64/LETTER_BASE: u64 = 65/'
mutate edid_pclk     edid   's/PCLK_UNIT_KHZ: u64 = 10/PCLK_UNIT_KHZ: u64 = 100/'
mutate edid_size     edid   's/CM_TO_MM: u64 = 10/CM_TO_MM: u64 = 1/'
mutate send_word     bits   's/AUX_CLOCK_BITS: u64 = 0x23f/AUX_CLOCK_BITS: u64 = 0x23e/'
mutate send_timeout  bits   's/AUX_TIMEOUT_MAX: u64 = 0x3/AUX_TIMEOUT_MAX: u64 = 0x2/'
mutate pack_order    aux    's/v = v << 8/v = (v >> 8) | (v << 24)/'
mutate recv_pause    aux    's/us(RECV_ERR_PAUSE_US)//'
mutate nack_ok       aux    's/    return E_NACK/    return E_OK/'
mutate defer_nack    aux    's/if (code \& REPLY_DEFER_MASK) != 0 {/if false {/'
mutate defer_retry   aux    's/MAX_DEFER_RETRIES: u64 = 7/MAX_DEFER_RETRIES: u64 = 1/'
mutate send_retry    aux    's/MAX_SEND_RETRIES: u64 = 5/MAX_SEND_RETRIES: u64 = 1/'
mutate no_mot        aux    's/REQ_I2C_READ | REQ_MOT$/REQ_I2C_READ/'
mutate no_offset_mot aux    's/REQ_I2C_WRITE | REQ_MOT/REQ_I2C_WRITE/'
mutate size_check    aux    's/if size == 0 || size > MAX_MSG {/if false {/'
mutate busy_check    aux    's/return E_BUSY/return E_OK/'
mutate short_reply   aux    's/var take: u64 = got - 1/var take: u64 = chunk/'
mutate cdclk_table   snap   's/return 450000$/return 450001/'
mutate bpc_table     snap   's/return 6$/return 7/'
mutate lanes_plus    snap   's/bits.DDI_LANES_MASK) + 1/bits.DDI_LANES_MASK)/'
mutate stride_unit   bits   's/PLANE_STRIDE_UNIT: u64 = 0x40/PLANE_STRIDE_UNIT: u64 = 0x20/'
mutate pp_shift      bits   's/PP_DELAY_SHIFT: u64 = 0x10/PP_DELAY_SHIFT: u64 = 0x11/'
mutate flip_align   flip   's/(surf \& PAGE_OFFSET_MASK) == 0/true/'
mutate flip_wide    flip   's/ \&\& surf <= bits.PLANE_SURF_MASK//'
mutate flip_nowait  flip   's/while n < LIVE_POLLS {/while n < 0 {/'
mutate flip_always  flip   's/    return F_TIMEOUT$/    return F_OK/'
mutate flip_nofall  flip   's/    wr(dispmap.plane_surf(), fallback)//'
mutate flip_rb_ok   flip   's/    return F_ROLLED_BACK/    return F_TIMEOUT/'
mutate flip_reg     regs   's/PLANE_SURFLIVE_1_A: u64 = 0x701ac/PLANE_SURFLIVE_1_A: u64 = 0x701a8/'

ORACLE=tools/intelgpu/phase2.fi
mutate pte_valid     ggtt   's/PTE_VALID: u64 = 1$/PTE_VALID: u64 = 3/'
mutate pte_mask      ggtt   's/PTE_PHYS_MASK: u64 = 0x7ffffff000/PTE_PHYS_MASK: u64 = 0x7fffffff00/'
mutate pte_base      ggtt   's/GGTT_BASE_OFFSET: u64 = 0x800000/GGTT_BASE_OFFSET: u64 = 0x400000/'
mutate pte_stride    ggtt   's/PTE_BYTES: u64 = 8$/PTE_BYTES: u64 = 4/'
mutate ggtt_noalign  ggtt   's/if (ggtt_off \& PAGE_MASK) != 0 || (phys \& PAGE_MASK) != 0 {/if false {/'
mutate ggtt_nolimit  ggtt   's/pages > MAX_PAGES {/false {/'
mutate ggtt_noverify ggtt   's/if !mapped_linear_attr(rd64, ggtt_off, phys, pages, attr) {/if false {/'
mutate ggtt_phys_adv ggtt   's/pte_encode_attr(phys + i \* PAGE_SIZE, attr))$/pte_encode_attr(phys, attr))/'
mutate ggtt_zero     ggtt   's/if pages == 0 || pages > MAX_PAGES {/if pages > MAX_PAGES {/'
mutate dbuf_nofront  dbuf   's/if !ggtt.mapped_linear(rd64, front_off, front_phys, pages) {/if false {/'
mutate dbuf_overlap  dbuf   's/if back_off < front_off + pages \* ggtt.PAGE_SIZE \&\& front_off < back_off + pages \* ggtt.PAGE_SIZE {/if false {/'
mutate dbuf_noswap   dbuf   's/(\*d).cur = 1 - (\*d).cur/(*d).cur = (*d).cur/'
mutate dbuf_nofall   dbuf   's/flip.flip_checked(rd, wr, us, target, shown(d))/flip.flip(rd, wr, us, target)/'
mutate dbuf_rbcount  dbuf   's/(\*d).rollbacks = (\*d).rollbacks + 1//'
mutate dbuf_rb_swap  dbuf   's/    if r == flip.F_ROLLED_BACK {/    if r == flip.F_ROLLED_BACK {\n        (*d).cur = 1 - (*d).cur/'
mutate dbuf_restore  dbuf   's/    (\*d).cur = 0\n    return D_OK/    return D_OK/;/^fn restore_front/,/^}/{s/    (\*d).cur = 0$//}'
mutate dbuf_mapfail  dbuf   's/if ggtt.map_linear(rd64, wr64, back_off, back_phys, pages) != ggtt.G_OK {/if false {/'
mutate wd_noarm      confirm 's/    (\*w).state = W_ARMED$/    (*w).state = W_IDLE/'
mutate wd_deadline   confirm 's/(\*w).deadline_ms = now_ms + timeout_ms/(*w).deadline_ms = timeout_ms/'
mutate wd_early      confirm 's/now_ms < (\*w).deadline_ms {/now_ms + 1 < (*w).deadline_ms {/'
mutate wd_norevert   confirm 's/^    revert()$//'
mutate wd_twice      confirm 's/if timeout_ms == 0 || (\*w).state == W_ARMED {/if timeout_ms == 0 {/'
mutate wd_confirm    confirm 's/if (\*w).state != W_ARMED {$/if false {/'
mutate wd_after      confirm 's/    (\*w).state = W_REVERTED/    (*w).state = W_IDLE/'
mutate ms_noroll     modeset 's/        revert(wr, s)$//'
mutate ms_nocheck    modeset 's/    if !matches(rd, m) || !running(rd) {/    if false {/'
mutate ms_norun      modeset 's/    if !running(rd) {$/    if false {/'
mutate ms_nomismatch modeset 's/    if !matches(rd, m) {$/    if false {/'
mutate ms_pack       modeset 's/((low - 1) \& LOW16)/(low \& LOW16)/'
mutate ms_shift      modeset 's/HIGH_SHIFT: u64 = 16/HIGH_SHIFT: u64 = 15/'
mutate ms_nosave     modeset 's/    (\*s).valid = true//'
mutate ms_vsync      modeset 's/rd(base + regs.T_VSYNC)$/rd(base + regs.T_VBLANK)/'
mutate ms_planeck    modeset 's/ \&\& (rd(dispmap.plane_ctl()) \& bits.ENABLE) != 0//'
mutate bb_noarm      backbuf 's/    (\*b).mode = B_DOUBLE$/    (*b).mode = B_OFF/'
mutate bb_drawshown  backbuf 's/return dbuf.hidden(d) == (\*d).back_off/return dbuf.shown(d) == (*d).back_off/'
mutate bb_noreset    backbuf 's/^        (\*b).misses = 0$//'
mutate bb_maxmiss    backbuf 's/MAX_MISSES: u64 = 3/MAX_MISSES: u64 = 1/'
mutate bb_nocopy     backbuf 's/    if drawn_back {/    if false {/'
mutate bb_nostuck    backbuf 's/(\*b).mode = B_SINGLE$/(*b).mode = B_OFF/'
mutate bb_idle       backbuf 's/    if (\*b).mode != B_DOUBLE {/    if false {/'
mutate bb_nocount    backbuf 's/(\*b).presented = (\*b).presented + 1//'
mutate bb_singledraw backbuf 's/        return shown_is_back(d)$/        return false/'
mutate bb_norbwait   backbuf 's/        if (\*b).misses < MAX_MISSES {/        if false {/'
mutate bb_stillon    backbuf 's/    (\*b).mode = B_OFF$/    (*b).mode = B_DOUBLE/'
ORACLE=tools/intelgpu/flush.fi
mutate fp_nowc       flushpol 's/    if wc_target {/    if false {/'
mutate fp_noopt      flushpol 's/    if has_clflushopt {/    if false {/'
mutate fp_noclf      flushpol 's/    if has_clflush {/    if true {/'
mutate fp_badline    flushpol 's/    if !line_valid(line) {/    if false {/'
mutate fp_unit       flushpol 's/LINE_UNIT: u64 = 8/LINE_UNIT: u64 = 4/'
mutate fp_shift      flushpol 's/LINE_SHIFT: u64 = 8/LINE_SHIFT: u64 = 7/'
mutate fp_pow2       flushpol 's/ \&\& (line \& (line - 1)) == 0//'
mutate fp_min        flushpol 's/LINE_MIN: u64 = 16/LINE_MIN: u64 = 4/'
mutate fp_max        flushpol 's/LINE_MAX: u64 = 256/LINE_MAX: u64 = 512/'
mutate fp_needs      flushpol 's/return policy != P_WC/return true/'
mutate fp_floor      flushpol 's/return addr \& (~(line - 1))/return addr/'
mutate fp_lastbyte   flushpol 's/first_line(addr + bytes - 1, line)/first_line(addr + bytes, line)/'
mutate fp_plusone    flushpol 's/(last - first) \/ line + 1/(last - first) \/ line/'
mutate fp_zero       flushpol 's/if bytes == 0 || !line_valid(line) {/if false {/'
mutate fp_nofence1   flushpol '0,/^    fence()$/{s/^    fence()$//}'
mutate fp_nofence2   flushpol ':a;N;$!ba;s/    fence()\n    return n/    return n/'
mutate fp_noflush    flushpol 's/^        flush_line(p)$//'
mutate fp_step       flushpol 's/p = p + line$/p = p + line + line/'
mutate fp_firstline  flushpol 's/var p: u64 = first_line(addr, line)/var p: u64 = addr/'
mutate fs_nomax      flushstat 's/if cycles > (\*s).max {/if false {/'
mutate fs_sum        flushstat 's/(\*s).sum = (\*s).sum + cycles/(*s).sum = cycles/'
mutate fs_last       flushstat 's/(\*s).last = cycles//'
mutate fs_lines      flushstat 's/(\*s).lines = (\*s).lines + lines//'
mutate fs_count      flushstat 's/(\*s).count = (\*s).count + 1//'
ORACLE=tools/intelgpu/engine.fi
mutate en_lri_posted  micmd   's/h = h | MI_LRI_POSTED/h = h/'
mutate en_store_ggtt  micmd   's/return mi(OP_STORE_DWORD_IMM, STORE_LEN_FIELD) | MI_USE_GGTT/return mi(OP_STORE_DWORD_IMM, STORE_LEN_FIELD)/'
mutate en_masked      engregs 's/return ((bits \& LOW16) << MASK_SHIFT) | (bits \& LOW16)/return bits \& LOW16/'
mutate en_ringctl     ring    's/((bytes - PAGE) \& RING_NR_PAGES) | RING_VALID/(bytes \& RING_NR_PAGES) | RING_VALID/'
mutate en_gap         ring    's/RING_GAP: u64 = 8/RING_GAP: u64 = 0/'
mutate en_pad         ring    's/emit(r, micmd.MI_NOOP)/(*r).tail = (*r).tail/'
mutate en_desc_valid  lrc     's/| DESC_LEGACY_32B | DESC_PRIVILEGE | DESC_VALID/| DESC_LEGACY_32B | DESC_PRIVILEGE/'
mutate en_ctxctl      lrc     's/CTRL_INHIBIT_SYN_SWITCH | CTRL_RESTORE_INHIBIT)/CTRL_INHIBIT_SYN_SWITCH)/'
mutate en_lrc_base    lrc     's/put(state, i, base + octets.ld64(regs, n \* 8))/put(state, i, octets.ld64(regs, n * 8))/'
mutate en_elsp_order  elsp    's/wr(port, desc >> 32)/wr(port, desc \& LOW32)/'
mutate en_csb_ack     elsp    's/^    ack(wr, base, (\*c).read)$//'
mutate en_csb_reset   elsp    's/if p >= engregs.CSB_ENTRIES {/if false {/'
mutate en_ack_bit     fwake   's/FORCEWAKE_KERNEL) == want/FORCEWAKE_KERNEL) != 2/'
mutate en_noack_keep  fwake   '0,/wr(req, engregs.masked_off(engregs.FORCEWAKE_KERNEL))/{s/wr(req, engregs.masked_off(engregs.FORCEWAKE_KERNEL))/us(0)/}'
mutate en_reset_skip  ereset  's/wr(engregs.GDRST, domain)/wr(engregs.GDRST, 0)/'
mutate en_reset_keep  ereset  's/wr(ctl, engregs.masked_off(engregs.RESET_REQUEST))//'
mutate en_stuck_ok    ereset  's/return R_STUCK/return R_OK/'
mutate bl_fill_op     blt     's/CMD_XY_COLOR_BLT: u64 = 0x54300005/CMD_XY_COLOR_BLT: u64 = 0x54200005/'
mutate bl_copy_len    blt     's/CMD_XY_SRC_COPY_BLT: u64 = 0x54f00008/CMD_XY_SRC_COPY_BLT: u64 = 0x54f00007/'
mutate bl_flush_cmd   blt     's/CMD_MI_FLUSH_DW: u64 = 0x13204002/CMD_MI_FLUSH_DW: u64 = 0x13200002/'
mutate bl_flush_gtt   blt     's/FLUSH_USE_GTT: u64 = 0x4/FLUSH_USE_GTT: u64 = 0x0/'
mutate bl_rop_fill    blt     's/ROP_COLOR_COPY: u64 = 0xf00000/ROP_COLOR_COPY: u64 = 0xcc0000/'
mutate bl_rop_copy    blt     's/ROP_SRC_COPY: u64 = 0xcc0000/ROP_SRC_COPY: u64 = 0xf00000/'
mutate bl_depth       blt     's/DEPTH_32: u64 = 0x3000000/DEPTH_32: u64 = 0x2000000/'
mutate bl_xy_swap     blt     's/return (y << COORD_SHIFT) | x/return (x << COORD_SHIFT) | y/'
mutate bl_addr_hi     blt     's/put(out, 5, dst >> 32)/put(out, 5, 0)/'
mutate bl_color       blt     's/put(out, 6, color)/put(out, 6, 0)/'
mutate bl_src_pitch   blt     's/put(out, 7, src_pitch)/put(out, 7, ctl \& 0xffff)/'
mutate bl_src_addr    blt     's/put(out, 8, src)/put(out, 8, dst)/'
mutate bl_rect_x      blt     's/if x2 \* PIXEL_BYTES > pitch {/if false {/'
mutate bl_rect_y      blt     's/return y2 \* pitch <= bytes/return true/'
mutate bl_rect_empty  blt     's/if x2 <= x1 || y2 <= y1 || /if /'
mutate bl_pitch_align blt     's/ || (pitch \& ADDR_ALIGN_MASK) != 0//'
mutate bl_disjoint    blt     's/return ax2 <= bx1 || bx2 <= ax1 || ay2 <= by1 || by2 <= ay1/return true/'
mutate bt_noflush     blit    's/let total: u64 = n + tail/let total: u64 = n/'
mutate bt_fill_count  blit    's/(\*b).fills = (\*b).fills + 1//'
mutate bt_copy_count  blit    's/(\*b).copies = (\*b).copies + 1//'
mutate bt_reject_cnt  blit    's/(\*b).rejects = (\*b).rejects + 1//'
mutate bt_error_cnt   blit    's/(\*b).errors = (\*b).errors + 1//'
mutate bt_surface_ok  blit    's/return (\*s).ggtt != 0 \&\& ((\*s).ggtt \& ADDR_ALIGN_MASK) == 0/return true/'
mutate bt_overlap     blit    's/if (\*d).ggtt == (\*src).ggtt \&\& !blt.rects_disjoint/if false \&\& !blt.rects_disjoint/'
mutate bt_src_check   blit    's/ || !blt.rect_ok((\*src).pitch, (\*src).bytes, sx, sy, sx + w, sy + h)//'
mutate bp_full_reset  blitpool 's/ \&\& (value \& ~engregs.GRDOM_BLT) == 0//'
mutate bp_layout_ctx  blitpool 's/CTX_AT: u64 = 0x1000/CTX_AT: u64 = 0x2000/'
mutate bp_scratch     blitpool 's/SCRATCH_OFFSET: u64 = 0x440/SCRATCH_OFFSET: u64 = 0x400/'
mutate bp_forcewake   blitpool 's/ || off == engregs.FORCEWAKE_GT/ || off == engregs.FORCEWAKE_RENDER/'
mutate en_mode_check  engine  's/\& engregs.RUN_LIST_ENABLE) == 0 {/\& 0) != 0 {/'
mutate en_seqno_off   engine  's/SEQNO_OFFSET: u64 = 0x400/SEQNO_OFFSET: u64 = 0x404/'
mutate en_align       engine  's/return ((\*l).ring_ggtt \& PAGE_MASK) == 0 \&\& /return /'
mutate en_skip_head   submit  's/lrc.set_head(engine.state_page(e), (\*e).ring.tail)//'
mutate en_reenable    submit  's/if !engine.enable_execlists(rd, wr, e) {/if false {/'
mutate en_dead_guard  submit  's/if (\*e).status != engine.E_READY {/if false {/'
mutate en_fw_put      submit  's/^    fwake.put(rd, wr, us, (\*e).lay.fw_req, (\*e).lay.fw_ack)$//'
mutate en_wait_long   submit  's/WAIT_POLLS: u64 = 100/WAIT_POLLS: u64 = 1000000/'
mutate en_fits        submit  's/if !ring.fits(/if false \&\& !ring.fits(/'
mutate en_size_cap    submit  's/if n > MAX_USER_DWORDS {/if false {/'
ORACLE=tools/intelgpu/rcs.fi
mutate rp_arb_op      rcsparse 's/MI_ARB_ON_OFF: u64 = 0x08/MI_ARB_ON_OFF: u64 = 0x09/'
mutate rp_bbe_op      rcsparse 's/MI_BATCH_BUFFER_END: u64 = 0x0a/MI_BATCH_BUFFER_END: u64 = 0x0b/'
mutate rp_sba_client  rcsparse 's/return mode == MODE_KERNEL/return true/'
mutate rp_pc_post     rcsparse 's/return (octets.ld32(batch, (at + 1) \* DWORD) \& PIPE_CONTROL_POST_SYNC_MASK) != 0/return false/'
mutate rp_pc_kernel   rcsparse 's/if class != GFX_PIPE_CONTROL || mode == MODE_KERNEL {/if class != GFX_PIPE_CONTROL {/'
mutate rp_len_bias    rcsparse 's/GFX_LEN_BIAS: u64 = 2/GFX_LEN_BIAS: u64 = 1/'
mutate rp_psel_len    rcsparse 's/    if class == GFX_PIPELINE_SELECT {/    if false {/'
mutate rp_trunc       rcsparse 's/            if at + len > dwords {/            if false {/'
mutate rp_range       rcsparse 's/ || dwords > MAX_DWORDS//'
mutate rp_cap         rcsparse 's/if packets >= MAX_PACKETS {/if false {/'
mutate rp_mi_gate     rcsparse 's/            if !mi_single(op) {/            if false {/'
mutate rp_aux_class   rcsparse 's/class == GFX_STATE_AUX || //'
mutate rp_count       rcsparse 's/return finish(res, packets + 1, at + 1, W_OK)/return finish(res, packets, at + 1, W_OK)/'
mutate rp_words       rcsparse 's/octets.st64(res, R_WORDS, at)/octets.st64(res, R_WORDS, 0)/'
mutate rp_bad_at      rcsparse 's/octets.st64(res, R_BAD_AT, at)/octets.st64(res, R_BAD_AT, 0)/'
mutate rp_no_end      rcsparse 's/    return finish(res, packets, at, W_NO_END)/    return finish(res, packets, at, W_OK)/'
mutate rp_len_mask    rcsparse 's/GFX_LEN_MASK: u64 = 0xff/GFX_LEN_MASK: u64 = 0x7f/'
mutate rp_blitter     rcsparse 's/TYPE_GFX: u64 = 3/TYPE_GFX: u64 = 2/'
ORACLE=tools/intelgpu/vblank.fi
mutate vb_frm_off     vblank 's/FRMCOUNT_A: u64 = 0x70040/FRMCOUNT_A: u64 = 0x70044/'
mutate vb_stride      vblank 's/PIPE_STRIDE: u64 = 0x1000/PIPE_STRIDE: u64 = 0x2000/'
mutate vb_master_bit  vblank 's/MASTER_PIPE_SHIFT: u64 = 16/MASTER_PIPE_SHIFT: u64 = 15/'
mutate vb_imr_off     vblank 's/IMR_OFFSET: u64 = 4/IMR_OFFSET: u64 = 8/'
mutate vb_ier_off     vblank 's/IER_OFFSET: u64 = 12/IER_OFFSET: u64 = 8/'
mutate vb_wrap        vblank 's/(frame_count(rd, pipe) + FRMCOUNT_SPAN - start)/(frame_count(rd, pipe) + FRMCOUNT_SPAN - start - 1)/'
mutate vb_noimr       vblank 's/    wr(pipe_imr(pipe), rd(pipe_imr(pipe)) \& (~PIPE_VBLANK) \& ALL_BITS)//'
mutate vb_noier       vblank 's/    wr(pipe_ier(pipe), rd(pipe_ier(pipe)) | PIPE_VBLANK)//'
mutate vb_nomaster    vblank 's/    wr(MASTER_IRQ, rd(MASTER_IRQ) | MASTER_ENABLE)//'
mutate vb_clobber_imr vblank 's/rd(pipe_imr(pipe)) \& (~PIPE_VBLANK) \& ALL_BITS)/0)/'
mutate vb_noargs      vblank 's/    if !valid(pipe) || frames == 0 {/    if false {/'
mutate vb_pend_master vblank 's/    if (rd(MASTER_IRQ) \& master_pipe_bit(pipe)) == 0 {/    if false {/'
mutate vb_status_bit  vblank 's/PIPE_VBLANK: u64 = 1$/PIPE_VBLANK: u64 = 2/'
mutate vb_dis_ier     vblank 's/    wr(pipe_ier(pipe), rd(pipe_ier(pipe)) \& (~PIPE_VBLANK) \& ALL_BITS)//'
mutate vb_pipes       vblank 's/MAX_PIPES: u64 = 3/MAX_PIPES: u64 = 4/'
mutate vb_ack_noop    vblank 's/^    wr(pipe_iir(pipe), PIPE_VBLANK)\n    return V_OK$/    return V_OK/;/^fn irq_ack/,/^}/{s/    wr(pipe_iir(pipe), PIPE_VBLANK)//}'
ORACLE=tools/intelgpu/vblirq.fi
mutate vi_gfx_off     vblirq 's/GFX_MSTR_IRQ: u64 = 0x190010/GFX_MSTR_IRQ: u64 = 0x190014/'
mutate vi_src_mask    vblirq 's/SRC_MASK: u64 = 9/SRC_MASK: u64 = 1/'
mutate vi_gen11_bound vblirq 's/GEN11_X10: u64 = 110/GEN11_X10: u64 = 100/'
mutate vi_iir_once    vblirq 's/IIR_CLEAR_WRITES: u64 = 2/IIR_CLEAR_WRITES: u64 = 1/'
mutate vi_top_first   vblirq '/^fn arm/,/^}/{s/    wr(GFX_MSTR_IRQ, MSTR_ENABLE)//}'
mutate vi_imr_clobber vblirq 's/wr(vblank.pipe_imr(pipe), (\*sv).imr \& (~src) \& ALL_BITS)/wr(vblank.pipe_imr(pipe), (~src) \& ALL_BITS)/'
mutate vi_ier_clobber vblirq 's/wr(vblank.pipe_ier(pipe), (\*sv).ier | src)/wr(vblank.pipe_ier(pipe), src)/'
mutate vi_imr_restore vblirq 's/wr(vblank.pipe_imr(pipe), (\*sv).imr)/wr(vblank.pipe_imr(pipe), ALL_BITS)/'
mutate vi_ack_all     vblirq 's/    wr(vblank.pipe_iir(pipe), got)/    wr(vblank.pipe_iir(pipe), ALL_BITS)/'
mutate vi_got_all     vblirq 's/    let got: u64 = rd(vblank.pipe_iir(pipe)) \& src/    let got: u64 = rd(vblank.pipe_iir(pipe))/'
mutate vi_no_rearm    vblirq 's/    if rearm {/    if true {/'
mutate vi_no_foreign  vblirq '/^fn service_gen9/,/^}/{s/        ev = ev | EV_FOREIGN/        ev = ev/}'
mutate vi_dead        vblirq 's/    if raw == MMIO_DEAD {/    if false {/'
mutate vi_master_zero vblirq '/^fn service_gen9/,/^}/{s/    wr(vblank.MASTER_IRQ, 0)//}'
mutate vi_allow_any   vblirq 's/        return (value \& (~MSTR_ENABLE) \& ALL_BITS) == 0/        return true/'
ORACLE=tools/intelgpu/vblwatch.fi
mutate vw_miss_limit  vblwatch 's/MISS_LIMIT: u64 = 8/MISS_LIMIT: u64 = 80/'
mutate vw_storm_edge  vblwatch 's/> STORM_LIMIT {/>= STORM_LIMIT {/'
mutate vw_no_reset    vblwatch '/^fn wait_result/,/^}/{s/        (\*w).misses = 0//}'
mutate vw_psr_skip    vblwatch 's/    if psr_in_self_refresh(psr_state) {/    if false {/'
mutate vw_psr_bit     vblwatch 's/PSR_STATE_SRDENT: u64 = 0x40000000/PSR_STATE_SRDENT: u64 = 0x20000000/'
mutate vw_tripped     vblwatch '/^fn begin/,/^}/{s/    if (\*w).tripped {/    if false {/}'
mutate vw_fallbacks   vblwatch 's/    (\*w).fallbacks = (\*w).fallbacks + 1//'
mutate vw_trip_twice  vblwatch '/^fn trip/,/^}/{s/    if (\*w).tripped {/    if false {/}'
mutate vw_phase       vblwatch '/^fn wait_result/,/^}/{s/    (\*w).phase = PH_PLAIN/    (*w).phase = PH_WAIT/}'
ORACLE=tools/intelgpu/ppgtt.fi
mutate pp_pwt         ppgtt 's/PPAT_UNCACHED: u64 = 0x18/PPAT_UNCACHED: u64 = 0x08/'
mutate pp_wt          ppgtt 's/PPAT_WT: u64 = 0x10/PPAT_WT: u64 = 0x08/'
mutate pp_wb          ppgtt 's/PPAT_WB: u64 = 0x80/PPAT_WB: u64 = 0x40/'
mutate pp_readonly    ppgtt 's/        pte = pte \& (~RW)/        pte = pte/'
mutate pp_phys_mask   ppgtt 's/PTE_PHYS_MASK: u64 = 0x7ffffff000/PTE_PHYS_MASK: u64 = 0xfffffffff000/'
mutate pp_pdp_shift   ppgtt 's/PDP_SHIFT: u64 = 30/PDP_SHIFT: u64 = 29/'
mutate pp_pd_shift    ppgtt 's/PD_SHIFT: u64 = 21/PD_SHIFT: u64 = 20/'
mutate pp_pt_shift    ppgtt 's/PT_SHIFT: u64 = 12/PT_SHIFT: u64 = 13/'
mutate pp_limit       ppgtt 's/VA_LIMIT: u64 = 0x100000000/VA_LIMIT: u64 = 0x200000000/'
mutate pp_pd_fill     ppgtt 's/        fill(pd, scratch_pde_pt(st))//'
mutate pp_exists      ppgtt 's/    if octets.ld64(at, 0) != scratch_pte(st) {/    if false {/'
mutate pp_nomem       ppgtt 's/    if used >= slot(st, S_POOL_PAGES) {/    if false {/'
mutate pp_unmap_clear ppgtt 's/    octets.st64(at, 0, scratch_pte(st))/    octets.st64(at, 0, 0)/'
mutate pp_count       ppgtt 's/    octets.st64(st, S_MAPPED, slot(st, S_MAPPED) + 1)//'
mutate pp_uncount     ppgtt 's/    octets.st64(st, S_MAPPED, slot(st, S_MAPPED) - 1)//'
mutate pp_ensure      ppgtt 's/    if pt != slot(st, S_SCRATCH_PT) {/    if true {/'
mutate pp_pt_fill     ppgtt 's/    fill(fresh, scratch_pte(st))//'
mutate pp_audit_pool  ppgtt 's/ || in_pool(st, pte \& PTE_PHYS_MASK)//'
mutate pp_audit_win   ppgtt 's/ || allowed(pte \& PTE_PHYS_MASK) == 0//'
mutate pp_audit_pde   ppgtt 's/ || !in_pool(st, pt)//'
mutate pp_ctx_ldw     ppgtt 's/CTX_LDW_AFTER_UDW: u64 = 2/CTX_LDW_AFTER_UDW: u64 = 1/'
mutate pp_ctx_step    ppgtt 's/CTX_PDP_STEP: u64 = 4/CTX_PDP_STEP: u64 = 2/'
mutate pp_ctx_low     ppgtt 's/ADDR_LOW_MASK: u64 = 0xffffffff/ADDR_LOW_MASK: u64 = 0xfffff/'
mutate pp_cache_range ppgtt 's/ || cache > CACHE_WB//'
mutate pp_va_align    ppgtt 's/ \&\& (va \& PAGE_MASK) == 0 \&\& (phys/ \&\& (phys/'
mutate pp_phys_align  ppgtt 's/ \&\& (phys \& PAGE_MASK) == 0 \&\& phys <=/ \&\& phys <=/'
mutate pp_phys_limit  ppgtt 's/ \&\& phys <= PTE_PHYS_MASK$//'
mutate pp_min_pool    ppgtt 's/ || pool_pages < MIN_POOL_PAGES//'
mutate pp_pool_align  ppgtt 's/ || (pool \& PAGE_MASK) != 0//'
mutate pp_pdp_range   ppgtt 's/    if n >= PDP_COUNT {/    if false {/'
ORACLE=tools/intelgpu/display.fi
mutate fd_bit       flipdone 's/FLIP_DONE_BIT: u64 = 8/FLIP_DONE_BIT: u64 = 16/'
mutate fd_cnt_off   flipdone 's/FLIPCOUNT_A: u64 = 0x70044/FLIPCOUNT_A: u64 = 0x70048/'
mutate fd_stamp_off flipdone 's/FLIPTMSTMP_A: u64 = 0x7004c/FLIPTMSTMP_A: u64 = 0x70050/'
mutate fd_moved     flipdone 's/COUNT_MASK) != 0 {/COUNT_MASK) > 1 {/'
mutate fd_noack     flipdone 's/^            ack(wr, pipe)$//'
mutate fd_master    flipdone 's/    if (rd(vblank.MASTER_IRQ) \& vblank.master_pipe_bit(pipe)) == 0 {/    if false {/'
mutate fd_noimr     flipdone 's/    wr(vblank.pipe_imr(pipe), rd(vblank.pipe_imr(pipe)) \& (~FLIP_DONE_BIT) \& ALL_BITS)//'
mutate fd_noier     flipdone 's/    wr(vblank.pipe_ier(pipe), rd(vblank.pipe_ier(pipe)) | FLIP_DONE_BIT)//'
mutate fd_pipes     flipdone 's/    return pipe < vblank.MAX_PIPES/    return pipe < 4/'
mutate pc_period    pace     's/MHZ_TO_PERIOD_US \/ refresh_mhz/MHZ_TO_PERIOD_US \/ (refresh_mhz + 1000)/'
mutate pc_fifo      pace     's/    if (\*p).mode == MODE_FIFO {/    if false {/'
mutate pc_drop      pace     's/    (\*p).dropped = (\*p).dropped + 1//'
mutate pc_missed    pace     's/(\*p).missed = (\*p).missed + gap - 1/(*p).missed = (*p).missed + gap/'
mutate pc_busy      pace     's/    (\*p).busy = false/    (*p).busy = true/'
mutate pc_late      pace     's/return wait_us(p, since_vblank_us) < budget_us/return false/'
mutate pc_refresh   pace     's/MAX_REFRESH_MHZ: u64 = 500000/MAX_REFRESH_MHZ: u64 = 900000/'
mutate ml_vic       modelist 's/if vic == 95 {/if vic == 96 {/'
mutate ml_rb_fp     modelist 's/RB_H_FPORCH: u64 = 48/RB_H_FPORCH: u64 = 40/'
mutate ml_clock     modelist 's/RB_CLOCK_STEP_KHZ: u64 = 250/RB_CLOCK_STEP_KHZ: u64 = 1/'
mutate ml_dedupe    modelist 's/    if n >= cap || known(list, n, m) {/    if n >= cap {/'
mutate ml_link      modelist 's/return pclk_khz \* bpp \/ BPP_DIV <= lanes \* symbol_khz/return true/'
mutate ml_cdclk     modelist 's/MAX_CDCLK_KHZ: u64 = 675000/MAX_CDCLK_KHZ: u64 = 700000/'
mutate ml_pref      modelist 's/    if n > 0 \&\& fits(list, 0, max_w, max_h, max_pclk) {/    if false {/'
mutate ml_aspect    modelist 's/ASPECT_16_10: u64 = 0/ASPECT_16_10: u64 = 5/'
mutate ml_vsync     modelist 's/^        return 7$/        return 8/'
mutate ml_est       modelist 's/(octets.ld8(p, O_ESTABLISHED + 1) \& 0x08) != 0/(octets.ld8(p, O_ESTABLISHED + 1) \& 0x10) != 0/'
mutate ml_blocks    modelist 's/MAX_BLOCKS: u64 = 4/MAX_BLOCKS: u64 = 8/'
mutate ml_cta_tag   modelist 's/CTA_TAG: u64 = 0x02/CTA_TAG: u64 = 0x70/'
mutate ml_dtd       edid     's/hact + hso + hsw/hact + hso/'
mutate ol_hpd_b     outputs  's/SDE_B_BIT: u64 = 21/SDE_B_BIT: u64 = 20/'
mutate ol_hpd_e     outputs  's/SDE_E_BIT: u64 = 25/SDE_E_BIT: u64 = 24/'
mutate ol_hpd_a     outputs  's/DE_PORT_A_BIT: u64 = 3/DE_PORT_A_BIT: u64 = 4/'
mutate ol_debounce  outputs  's/DEBOUNCE_SAMPLES: u64 = 3/DEBOUNCE_SAMPLES: u64 = 2/'
mutate ol_max       outputs  's/OUT_MAX: u64 = 3/OUT_MAX: u64 = 4/'
mutate ol_extend_x  outputs  's/        x = x + m.hactive/        x = x + 0/'
mutate ol_fbw       outputs  's/    if right > max_fb_w {/    if false {/'
mutate ol_fbh       outputs  's/    if bottom > max_fb_h {/    if false {/'
mutate ol_clk       outputs  's/        if !modelist.cdclk_ok(m.pclk_khz) {/        if false {/'
mutate ol_nomode    outputs  's/        if field(t, i, F_MODE) == modelist.NONE {/        if false {/'
mutate ol_mirror    outputs  's/        if area > best_area \&\& /        if area > 0 \&\& /'
mutate ol_port_e    outputs  's/PORT_E: u64 = 4/PORT_E: u64 = 5/'
ORACLE=tools/intelgpu/rcsrun.fi
mutate rb_prim_len  rcsbatch 's/PRIMITIVE: u64 = 0x7b000005/PRIMITIVE: u64 = 0x7b000004/'
mutate rb_topo      rcsbatch 's/TOPO_TRILIST: u64 = 4/TOPO_TRILIST: u64 = 5/'
mutate rb_stride    rcsbatch 's/ || stride == 0//'
mutate rb_rect      rcsbatch 's/w <= RECT_MAX \&\& //'
mutate rb_vb_hdr    rcsbatch 's/VERTEX_BUFFERS: u64 = 0x78080003/VERTEX_BUFFERS: u64 = 0x78080002/'
mutate rb_cap       rcsbatch 's/MAX_BATCH_DWORDS: u64 = 32/MAX_BATCH_DWORDS: u64 = 8/'
mutate rr_walk      rcsrun   's/    if rcsparse.walk((\*b).cpu, (\*b).dwords, rcsparse.MODE_CLIENT, (\*b).walk) != rcsparse.W_OK {/    if false {/'
mutate rr_align     rcsrun   's/    if ((\*b).ggtt \& ADDR_ALIGN_MASK) != 0 {/    if false {/'
mutate rr_op        rcsrun   's/OP_BATCH_BUFFER_START: u64 = 0x31/OP_BATCH_BUFFER_START: u64 = 0x30/'
mutate rr_fw        engclass 's/fw_req: engregs.FORCEWAKE_RENDER, fw_ack: engregs.FORCEWAKE_ACK_RENDER/fw_req: engregs.FORCEWAKE_GT, fw_ack: engregs.FORCEWAKE_ACK_GT/'
mutate rr_fw_put    submit   's/^    fwake.put(rd, wr, us, (\*e).lay.fw_req, (\*e).lay.fw_ack)$//'
mutate rr_rcs_image engclass 's/image: lrc.IMAGE_RCS/image: lrc.IMAGE_XCS/'
mutate rr_hi        rcsrun   's/octets.st32(out, 8, ggtt >> ADDR_HIGH_SHIFT)/octets.st32(out, 8, 0)/'
mutate rr_rcs_base  engregs  's/RCS_BASE: u64 = 0x2000/RCS_BASE: u64 = 0x2400/'
ORACLE=tools/intelgpu/rcsctx.fi
mutate rc_pwr_reg   lrc      's/RCS_BLOCK3_REGS: \[u64; 1\] = \[0xc8\]/RCS_BLOCK3_REGS: [u64; 1] = [0x200]/'
mutate rc_posted    lrc      's/BLOCK3_COUNT, base, false, false)/BLOCK3_COUNT, base, true, false)/'
mutate rc_block4    lrc      's/RCS_BLOCK4_NOPS_BEFORE: u64 = 13/RCS_BLOCK4_NOPS_BEFORE: u64 = 12/'
mutate rc_ctx_size  lrc      's/RCS_CTX_BYTES: u64 = 0x16000/RCS_CTX_BYTES: u64 = 0x2000/'
mutate rc_pool_ctx  rcspool  's/CTX_AT: u64 = 0x2000/CTX_AT: u64 = 0x1000/'
mutate rc_dispatch  lrc      's/    if kind == IMAGE_RCS {/    if false {/'
ORACLE=tools/intelgpu/probe.fi
mutate pat_lo ppat 's/BDW_LO: u64 = 0x000e0d07/BDW_LO: u64 = 0x000e0d06/'
mutate pat_hi ppat 's/BDW_HI: u64 = 0x3f2f1f0f/BDW_HI: u64 = 0x3f2f1f0e/'
mutate pat_split ppat 's/ENTRIES_PER_REG: u64 = 4/ENTRIES_PER_REG: u64 = 3/'
mutate pat_type ppat 's/TYPE_MASK: u64 = 3/TYPE_MASK: u64 = 7/'
mutate pat_range ppat 's/if index >= ENTRIES {/if false {/'
mutate pat_write_hi ppat 's/return off == HI \&\& value == BDW_HI/return off == HI/'
mutate pat_write_lo ppat 's/        return value == BDW_LO/        return true/'
mutate pat_uc ppat 's/TYPE_UC: u64 = 0/TYPE_UC: u64 = 1/'
mutate pat_off ppat 's/LO: u64 = 0x40e0/LO: u64 = 0x40e8/'
mutate gtattr_attr_mask ggtt 's/PTE_ATTR_MASK: u64 = 0x98/PTE_ATTR_MASK: u64 = 0x18/'
mutate gtattr_attr_uc ggtt 's/ATTR_UNCACHED: u64 = 0x18/ATTR_UNCACHED: u64 = 0x08/'
mutate gtattr_attr_wb ggtt 's/ATTR_WRITE_BACK: u64 = 0x80/ATTR_WRITE_BACK: u64 = 0x20/'
mutate gtattr_flush_reg ggtt 's/FLUSH_CNTL: u64 = 0x101008/FLUSH_CNTL: u64 = 0x101004/'
mutate gtattr_flush_en ggtt 's/FLUSH_EN: u64 = 1/FLUSH_EN: u64 = 0/'
mutate gtattr_flush_gen ggtt 's/return gen_x10 == ids.GEN_SKL || gen_x10 == ids.GEN_KBL/return gen_x10 != 0/'
mutate gtattr_flush_post ggtt 's/    let _r: u64 = rd(FLUSH_CNTL)//'
mutate gtattr_default ggtt 's/    return pte_encode_attr(phys, ATTR_DEFAULT)/    return pte_encode_attr(phys, ATTR_UNCACHED)/'
mutate bprobe_attr_uc blitprobe 's/        return ggtt.ATTR_UNCACHED/        return ggtt.ATTR_WRITE_THROUGH/'
mutate bprobe_tile_rgb blitprobe 's/TILE_RGB: u64 = 0x00ffff/TILE_RGB: u64 = 0x00fffe/'
mutate bprobe_mark_rgb blitprobe 's/MARK_RGB: u64 = 0xff00ff/MARK_RGB: u64 = 0xff00fe/'
mutate bprobe_poison blitprobe 's/POISON_BASE: u64 = 0xdead0000/POISON_BASE: u64 = 0xdead0100/'
mutate bprobe_tag blitprobe 's/TAG_SHIFT: u64 = 24/TAG_SHIFT: u64 = 23/'
mutate bprobe_sample_x blitprobe 's/        return TILE_WIDTH - 1/        return TILE_WIDTH/'
mutate bprobe_sample_y blitprobe 's/return MARK_ROWS - 1$/return MARK_ROWS/'
mutate bprobe_tile_kind blitprobe 's/return k != 2 \&\& k != 5/return k != 2/'
mutate bprobe_pat_bit blitprobe 's/mask = mask | (1 << k)/mask = mask | 1/'
mutate bprobe_rect_mid blitprobe 's/mask = mask | 16/mask = mask | 8/'
mutate bprobe_pick_a blitprobe 's/    if mask_a == full {/    if mask_b == full {/'
mutate bprobe_pick_pref blitprobe 's/    if mask_a == full {/    if mask_a == full \&\& mask_b != full {/'
mutate bprobe_variants blitprobe 's/VARIANTS: u64 = 4/VARIANTS: u64 = 3/'
mutate bprobe_tile_w blitprobe 's/TILE_WIDTH: u64 = 96/TILE_WIDTH: u64 = 95/'
mutate bprobe_rows blitprobe 's/MARK_ROWS: u64 = 48/MARK_ROWS: u64 = 47/'
ORACLE=tools/intelgpu/oracle.fi

ORACLE=tools/intelgpu/engidle.fi
mutate eng_idle_bit      engidle 's/(value \& engregs.MODE_IDLE) == 0/(value \& engregs.MODE_IDLE) != 0/'
mutate eng_gen_split     engidle 's/GEN_ICL: u64 = 110/GEN_ICL: u64 = 120/'
mutate eng_video_base    engidle 's/VCS0_BASE_GEN11: u64 = 0x1C0000/VCS0_BASE_GEN11: u64 = 0x1C4000/'
mutate eng_enhance_gen9  engidle 's/VECS0_BASE_GEN9: u64 = 0x1A000/VECS0_BASE_GEN9: u64 = 0x1C000/'
mutate eng_copy_base     engidle 's/    if engine == ENG_COPY {/    if engine == ENG_RENDER {/'
mutate eng_rc6_gate      engidle 's/!= RC0 {/== RC0 {/'
ORACLE=tools/intelgpu/rc6.fi
mutate rc6_ctl_word      rc6 's/CTL_RC6_ENABLE: u64 = 1 << 18/CTL_RC6_ENABLE: u64 = 1 << 17/'
mutate rc6_no_fwake      rc6 's/if fwake.get(rd, wr, us, engregs.FORCEWAKE_GT, engregs.FORCEWAKE_ACK_GT) != fwake.W_OK {/if false {/'
mutate rc6_no_verify     rc6 's/if !latched {/if false {/'
mutate rc6_gen_floor     rc6 's/GEN_ICL: u64 = 110/GEN_ICL: u64 = 90/'
mutate rc6_open_ctl      rc6 's/return value == CTL_ENABLE || value == 0/return true/'
mutate rc6_threshold     rc6 's/RC6_THRESHOLD_VALUE: u64 = 50000/RC6_THRESHOLD_VALUE: u64 = 0/'
mutate rc6_threshold_off rc6 's/RC6_THRESHOLD: u64 = 0xA0B8/RC6_THRESHOLD: u64 = 0xA028/'
mutate rc6_no_edge       rc6 's/    wr(RC6_CONTROL, 0)/    wr(RC6_CONTROL, CTL_ENABLE)/'
mutate rc6_pg_enable     rc6 's/PG_ENABLE_VALUE: u64 = 7/PG_ENABLE_VALUE: u64 = 0/'
mutate rc6_open_pg       rc6 's/return value == PG_ENABLE_VALUE || value == 0/return true/'

ORACLE=tools/intelgpu/dmc.fi
mutate dmc_evt_clk       dmc 's/EVT_ID_CLK_MSEC: u64 = 0xBF/EVT_ID_CLK_MSEC: u64 = 0xBE/'
mutate dmc_evt_vblank    dmc 's/EVT_ID_VBLANK_A: u64 = 0x32/EVT_ID_VBLANK_A: u64 = 0x33/'
mutate dmc_no_evt_first  dmc 's/^    disable_event_handlers(wr)$//'
mutate dmc_no_readback   dmc 's/^    return rd(g_base) == .*/    return true/'
mutate dmc_mmio_range    dmc 's/MAIN_MMIO_START: u64 = 0x8F000/MAIN_MMIO_START: u64 = 0/'
mutate dmc_open_dc       dmc 's/return (value \& 0xFFFFFFFC) == 0/return true/'
mutate dmc_dc_word       dmc 's/DC_UPTO_DC6: u64 = 2/DC_UPTO_DC6: u64 = 8/'
mutate dmc_pkg_entry     dmc 's/return octets.ld32(data, e + 4)/return octets.ld32(data, e + 8)/'
mutate dmc_size_cap      dmc 's/MAX_PAYLOAD_BYTES: u64 = 0x6000/MAX_PAYLOAD_BYTES: u64 = 0x60000/'
ORACLE=tools/intelgpu/psrcaps.fi
mutate psr_setup_step    psr 's/SETUP_STEP_US: u64 = 55/SETUP_STEP_US: u64 = 50/'
mutate psr_y_bit         psr 's/CAPS_Y_COORD: u64 = 1 << 4/CAPS_Y_COORD: u64 = 1 << 5/'
ORACLE=tools/intelgpu/psrenable.fi
mutate psre_ctl_enable   psrenable 's/CTL_ENABLE: u64 = 1 << 31/CTL_ENABLE: u64 = 1 << 30/'
mutate psre_debug_memup  psrenable 's/DEBUG_MASK_MEMUP: u64 = 1 << 26/DEBUG_MASK_MEMUP: u64 = 1 << 24/'
mutate psre_vsc_header   psrenable 's/VSC_HEADER_PSR1: u64 = 0x08020700/VSC_HEADER_PSR1: u64 = 0x08020000/'
mutate psre_sink_value   psrenable 's/SINK_EN_CFG_VALUE: u64 = 0x05/SINK_EN_CFG_VALUE: u64 = 0x03/'
mutate psre_no_verify    psrenable 's/ || (cfg \& SINK_EN_CFG_VALUE) != SINK_EN_CFG_VALUE//'
mutate psre_no_latch     psrenable 's/if (rd(ctl_reg()) \& CTL_ENABLE) == 0 {/if false {/'
mutate psre_min_idle     psrenable 's/MIN_IDLE_FRAMES: u64 = 6/MIN_IDLE_FRAMES: u64 = 1/'
mutate psre_open_debug   psrenable 's/return value == DEBUG_MASK/return true/'
mutate psre_idle_polls   psrenable 's/IDLE_POLLS: u64 = 50/IDLE_POLLS: u64 = 5/'
mutate psre_tps3_bit     psrenable 's/DPCD_TPS3_BIT: u64 = 0x40/DPCD_TPS3_BIT: u64 = 0x20/'
mutate psre_latency_addr psrenable 's/DPCD_SYNC_LATENCY: u64 = 0x2009/DPCD_SYNC_LATENCY: u64 = 0x2008/'
mutate psre_sink_status  psrenable 's/DPCD_PSR_ERROR_STATUS: u64 = 0x2006/DPCD_PSR_ERROR_STATUS: u64 = 0x2007/'
mutate psre_open_ctl     psrenable 's/return (value \& ~CTL_ALLOWED) == 0 || (value \& CTL_ENABLE) == 0/return true/'

ORACLE=tools/intelgpu/pwwell.fi
mutate pw_ctl_addr    pwwell 's/CTL_DRIVER: u64 = 0x45404/CTL_DRIVER: u64 = 0x45400/'
mutate pw_state_bit   pwwell 's/    return 1 << (well \* 2)/    return 2 << (well * 2)/'
mutate pw_req_bit     pwwell 's/    return 2 << (well \* 2)/    return 1 << (well * 2)/'
mutate pw_first_well  pwwell 's/FIRST_RELEASED: u64 = 1/FIRST_RELEASED: u64 = 2/'
mutate pw_open_guard  pwwell 's/return (value \& req_bit(PW1)) != 0 \&\& (value \& ~REQ_BITS_MASK) == 0/return true/'
mutate pw_no_wait     pwwell 's/    while polls < OFF_POLLS {/    while polls < 0 {/'
mutate pw_no_dead     pwwell 's/    if raw == R_DEAD {/    if false {/'
mutate pw_state_write pwwell 's/var ctl: u64 = raw \& REQ_BITS_MASK/var ctl: u64 = raw/'

ORACLE=tools/intelgpu/gen12.fi
mutate g12_tgl_id      idsgen12     's/d == 0x9a49 ||/d == 0x9a4a ||/'
mutate g12_icl_id      idsgen12     's/d == 0x8a52 ||/d == 0x8a55 ||/'
mutate g12_adl_id      idsgen12     's/d == 0x46a6 ||/d == 0x46a7 ||/'
mutate g12_trans_stride dispmap     's/PIPE_STRIDE: u64 = 0x1000/PIPE_STRIDE: u64 = 0x2000/'
mutate g12_edp_base    dispmap      's/return regs.TRANS_EDP/return regs.TRANS_A/'
mutate g12_plane_surf  dispmap      's/return regs.PLANE_SURF_1_A + g_pipe/return regs.PLANE_SURF_1_A + 0 * g_pipe/'
mutate g12_pipe_scan   dispmap      's/while p < PIPE_COUNT {/while p < 1 {/'
mutate g12_plane_gate  dispmap      's/ \&\& (rd(regs.PLANE_CTL_1_A + off) \& bits.ENABLE) != 0//'
mutate g12_tiling      scanout      's/\& bits.PLANE_TILING_MASK) != 0/\& 0) != 0/'
mutate g12_rotate      scanout      's/ROTATE_MASK | //'
mutate g12_format      scanout      's/FORMAT_XRGB8888_GEN11: u64 = 8/FORMAT_XRGB8888_GEN11: u64 = 4/'
mutate g12_proven      nativepolicy 's/    return ids.uses_gen9_engines(gen) || gen == ids.GEN_TGL/    return gen == ids.GEN_TGL/'
mutate g12_hp_proven   nativepolicy 's/    return ids.uses_gen9_engines(gen) || gen == ids.GEN_TGL/    return ids.uses_gen9_engines(gen)/'
mutate g12_one_id       nativepolicy 's/    return display_gen_proven(ids.gen_x10(vendor, device))/    return display_gen_proven(ids.gen_x10(vendor, device)) || device == 0x8a52/'
mutate g12_armed       nativepolicy 's/return fallback_armed \&\& /return /'
mutate g12_safeboot    nativepolicy 's/\&\& !safe_boot //'
mutate g12_engines     nativepolicy 's/^    return ids.uses_gen9_engines(gen) || ids.uses_gen12_engines(gen)/    return true/'
ORACLE=tools/intelgpu/surface.fi
mutate sf_format   scanout  's/FORMAT_XRGB8888_GEN11: u64 = 8/FORMAT_XRGB8888_GEN11: u64 = 9/'
mutate sf_media    scanout  's/MEDIA_DECOMPRESSION_GEN12: u64 = 0x10/MEDIA_DECOMPRESSION_GEN12: u64 = 0x20/'
mutate sf_conf     dispmap  's/PIPECONF_BASE: u64 = regs.PIPECONF_A/PIPECONF_BASE: u64 = regs.PIPECONF_B/'
mutate sf_trans    dispmap  's/    return regs.TRANS_A + g_pipe \* PIPE_STRIDE$/    return regs.TRANS_B + g_pipe * PIPE_STRIDE/'
mutate sf_pipesrc  dispmap  's/PIPESRC_OFFSET: u64 = 0x1c/PIPESRC_OFFSET: u64 = 0x18/'
mutate sf_ddb_end  hwcursor 's/DDB_END_SHIFT: u64 = 16/DDB_END_SHIFT: u64 = 15/'
mutate sf_ddb_zero hwcursor 's/    if end == 0 || end < start {/    if end < start {/'
mutate sf_frames   vblank   's/FRMCOUNT_A: u64 = 0x70040/FRMCOUNT_A: u64 = 0x70044/'
mutate sf_psr_off  psr      's/PSR1_CTL_OFFSET: u64 = 0x800/PSR1_CTL_OFFSET: u64 = 0x804/'
mutate sf_psr2_off psr      's/PSR2_CTL_OFFSET: u64 = 0x900/PSR2_CTL_OFFSET: u64 = 0x904/'
mutate sf_psr_gen9 psr      's/    if dispmap.gen9_layout() || !dispmap.active() {/    if !dispmap.active() {/'
mutate sf_psr_dead psr      's/    return v != regs.MMIO_DEAD \&\& (v \& bits.ENABLE) != 0/    return (v \& bits.ENABLE) != 0/'
mutate sf_psr_only1 psr     's/ || reg_on(rd(ctl2_reg()))//'
mutate sf_aux_size bits     's/AUX_SIZE_SHIFT: u64 = 0x14/AUX_SIZE_SHIFT: u64 = 0x13/'
mutate sf_aux_busy bits     's/AUX_BUSY: u64 = 0x80000000/AUX_BUSY: u64 = 0x40000000/'
mutate cd_blocks     curddb 's/CURSOR_BLOCKS: u64 = 32/CURSOR_BLOCKS: u64 = 16/'
mutate cd_end_shift  curddb 's/DDB_END_SHIFT: u64 = 16/DDB_END_SHIFT: u64 = 15/'
mutate cd_end_incl   curddb 's/return ((end_excl - 1) << DDB_END_SHIFT) | start/return (end_excl << DDB_END_SHIFT) | start/'
mutate cd_lines_sh   curddb 's/WM_LINES_SHIFT: u64 = 14/WM_LINES_SHIFT: u64 = 13/'
mutate cd_wm_en      curddb 's/WM_EN: u64 = 0x80000000/WM_EN: u64 = 0x40000000/'
mutate cd_method2    curddb 's/        selected = lines2 \* bpl \* FIX_ONE/        selected = m1/'
mutate cd_plus1      curddb 's/var blocks: u64 = ceil_div(selected, FIX_ONE) + 1/var blocks: u64 = ceil_div(selected, FIX_ONE)/'
mutate cd_m1_plus1   curddb 's/return ceil_div(num << FIX_SHIFT, den) + FIX_ONE/return ceil_div(num << FIX_SHIFT, den)/'
mutate cd_bpl        curddb 's/return ceil_div(CURSOR_BYTES_PER_LINE, BLOCK_BYTES) + 1/return ceil_div(CURSOR_BYTES_PER_LINE, BLOCK_BYTES)/'
mutate cd_linetime   curddb 's/    if latency >= linetime_us {/    if latency > linetime_us + 100 {/'
mutate cd_min_ddb    curddb 's/ || min_ddb > CURSOR_BLOCKS//'
mutate cd_latency    curddb 's|return lines \* htotal \* KHZ_PER_US_DEN / pclk_khz|return lines * htotal / pclk_khz|'
mutate cd_levels     curddb 's/            if need > new_blocks {/            if need > new_blocks + 4096 {/'
mutate cd_levels_en  curddb 's/        if (raw \& WM_EN) != 0 {/        if false {/'
mutate cd_single     curddb 's/    return lit == 1/    return true/'
mutate cd_have_ddb   curddb 's/    if hwcursor.ddb_blocks(cur_raw) != 0 {/    if false {/'
mutate cd_range      curddb 's/    if blocks <= CURSOR_BLOCKS {/    if blocks < CURSOR_BLOCKS {/'
mutate cd_no_wm0     curddb 's/    if (wm0 \& WM_EN) == 0 || wm_lines(wm0) == 0 {/    if wm_lines(wm0) == 0 {/'
mutate cd_timing     curddb 's/    if pclk_khz == 0 || htotal == 0 {/    if pclk_khz == 0 {/'
mutate cd_dead       curddb 's/    if plane_raw == regs.MMIO_DEAD || cur_raw == regs.MMIO_DEAD || wm0 == regs.MMIO_DEAD {/    if false {/'
mutate cd_write_wm   curddb 's/off == dispmap.cur_wm(0)/off == dispmap.cur_wm(1)/'
mutate cd_wm_stride  dispmap 's/const WM_LEVEL_STRIDE: u64 = 4/const WM_LEVEL_STRIDE: u64 = 8/'
mutate cd_buf_off    regs   's/PLANE_BUF_CFG_1_A: u64 = 0x7027c/PLANE_BUF_CFG_1_A: u64 = 0x70278/'
mutate cd_pwm_off    regs   's/PLANE_WM_1_A_0: u64 = 0x70240/PLANE_WM_1_A_0: u64 = 0x70140/'
mutate cd_cwm_off    regs   's/CUR_WM_A_0: u64 = 0x70140/CUR_WM_A_0: u64 = 0x70240/'
ORACLE=tools/intelgpu/rcs12ctx.fi
mutate r12_block5_count lrc 's/RCS12_BLOCK5_COUNT: u64 = 51/RCS12_BLOCK5_COUNT: u64 = 50/'
mutate r12_block3_reg   lrc 's/RCS12_BLOCK3_REGS: \[u64; 3\] = \[0x1b0,/RCS12_BLOCK3_REGS: [u64; 3] = [0x1b4,/'
mutate r12_pwr_posted   lrc 's/RCS12_BLOCK4_COUNT, base, false, true)/RCS12_BLOCK4_COUNT, base, true, true)/'
mutate r12_cs_mmio      lrc 's/RCS12_BLOCK5_COUNT, base, true, true)/RCS12_BLOCK5_COUNT, base, true, false)/'
mutate r12_nops_before5 lrc 's/RCS12_BLOCK5_NOPS_BEFORE: u64 = 13/RCS12_BLOCK5_NOPS_BEFORE: u64 = 12/'
mutate r12_nops_before4 lrc 's/RCS12_BLOCK4_NOPS_BEFORE: u64 = 6/RCS12_BLOCK4_NOPS_BEFORE: u64 = 5/'
mutate r12_end_cmd      lrc 's/close_image(state, i + 1, micmd.MI_BATCH_BUFFER_END_GEN11/close_image(state, i + 1, micmd.MI_BATCH_BUFFER_END/'
mutate r12_last_regs    lrc 's/    0x68, 0x84$/    0x68, 0x88/'
mutate r12_gpr_step     lrc 's/0x634, 0x638, 0x63c,$/0x634, 0x638, 0x640,/'
mutate r12_ctx_pages    lrc 's/RCS12_CTX_BYTES: u64 = 0xe000/RCS12_CTX_BYTES: u64 = 0x12000/'
mutate r12_class_gen12  engclass 's/image: lrc.IMAGE_RCS12, ctx_bytes: lrc.RCS12_CTX_BYTES, gen12: true/image: lrc.IMAGE_RCS12, ctx_bytes: lrc.RCS12_CTX_BYTES, gen12: false/'
ORACLE=tools/intelgpu/engine12.fi
mutate en12_domain      engregs  's/GRDOM_BLT_GEN11: u64 = 0x4/GRDOM_BLT_GEN11: u64 = 0x8/'
mutate en12_load_bit    engregs  's/EL_CTRL_LOAD: u64 = 0x1/EL_CTRL_LOAD: u64 = 0x2/'
mutate en12_sq_base     engregs  's/RING_EXECLIST_SQ: u64 = 0x510/RING_EXECLIST_SQ: u64 = 0x514/'
mutate en12_ctl_reg     engregs  's/RING_EXECLIST_CTL: u64 = 0x550/RING_EXECLIST_CTL: u64 = 0x554/'
mutate en12_legacy_bit  engregs  's/DISABLE_LEGACY_MODE: u64 = 0x8/DISABLE_LEGACY_MODE: u64 = 0x10/'
mutate en12_csb_reset   engregs  's/CSB_PTR_RESET_GEN11: u64 = 0xffff0b0b/CSB_PTR_RESET_GEN11: u64 = 0xffff0a0a/'
mutate en12_csb_dw      engregs  's/HWSP_CSB_WRITE_DW: u64 = 0x2f/HWSP_CSB_WRITE_DW: u64 = 0x1f/'
mutate en12_lri_cs      micmd    's/MI_LRI_CS_MMIO: u64 = 0x80000/MI_LRI_CS_MMIO: u64 = 0x0/'
mutate en12_bb_end      micmd    's/MI_BATCH_BUFFER_END_GEN11: u64 = 0x05000001/MI_BATCH_BUFFER_END_GEN11: u64 = 0x05000000/'
mutate en12_mode64      lrc      's/DESC_LEGACY_64B: u64 = 0x18/DESC_LEGACY_64B: u64 = 0x8/'
mutate en12_class_shift lrc      's/CCID_CLASS_SHIFT: u64 = 29/CCID_CLASS_SHIFT: u64 = 28/'
mutate en12_id_shift    lrc      's/CCID_ID_SHIFT: u64 = 5/CCID_ID_SHIFT: u64 = 4/'
mutate en12_reg_2b4     lrc      's/0x180, 0x2b4\]/0x180, 0x2b8]/'
mutate en12_nops        lrc      's/BLOCK12_2_NOPS_BEFORE: u64 = 5/BLOCK12_2_NOPS_BEFORE: u64 = 3/'
mutate en12_ctx_ctl     lrc      's/return engregs.masked_on(CTRL_INHIBIT_SYN_SWITCH | CTRL_RESTORE_INHIBIT)$/return engregs.masked_on(CTRL_INHIBIT_SYN_SWITCH)/'
mutate en12_block_flag  lrc      's/BLOCK12_1_COUNT, base, true, true)/BLOCK12_1_COUNT, base, true, false)/'
mutate en12_bb_used     lrc      's/close_image(state, i, micmd.MI_BATCH_BUFFER_END_GEN11,/close_image(state, i, micmd.MI_BATCH_BUFFER_END,/'
mutate en12_img_kind    lrc      's/if kind == IMAGE_XCS12 {/if false {/'
mutate en12_sq_port1    elsp     's/^    wr(sq + ELSQ_PORT_BYTES, 0)$//'
mutate en12_sq_order    elsp     's/^    wr(sq, desc \& LOW32)$/    wr(sq, desc >> 32)/'
mutate en12_sq_nokick   elsp     's/^    wr(engregs.eng(base, engregs.RING_EXECLIST_CTL), engregs.EL_CTRL_LOAD)$//'
mutate en12_csb_idle    elsp     's/== CSB_IDLE_CTX \&\& st != CSB_UNWRITTEN/!= CSB_IDLE_CTX \&\& st != CSB_UNWRITTEN/'
mutate en12_csb_wrap    elsp     's/(\*c).read = ((\*c).read + 1) % engregs.CSB_ENTRIES_GEN11/(*c).read = ((*c).read + 1) % 8/'
mutate en12_csb_ptr0    elsp     's/octets.st32(hws, engregs.HWSP_CSB_WRITE_DW \* DWORD, engregs.CSB_ENTRIES_GEN11 - 1)/octets.st32(hws, engregs.HWSP_CSB_WRITE_DW * DWORD, 0)/'
mutate en12_hwstam      engine   's/^    wr(engregs.eng(base, engregs.RING_HWSTAM), LOW32)$//'
mutate en12_mode_check  engine   's/(rd(engregs.eng(base, engregs.RING_MODE)) \& engregs.DISABLE_LEGACY_MODE) != 0/(rd(engregs.eng(base, engregs.RING_MODE)) \& engregs.RUN_LIST_ENABLE) != 0/'
mutate en12_desc        engine   's/return lrc.descriptor12((\*e).lay.ctx_ggtt, CTX_ID, (\*e).lay.class_id)/return lrc.descriptor((*e).lay.ctx_ggtt, CTX_ID)/'
mutate en12_csb_regw    engine   's/^    wr(engregs.eng(base, engregs.RING_CSB_PTR), engregs.CSB_PTR_RESET_GEN11)$//'
mutate en12_csb_hwsp    engine   's/^    elsp.reset_hwsp((\*e).lay.hws_cpu, \&(\*e).csb)$//'
mutate en12_elsp        submit   's/elsp.submit_elsq(wr,/elsp.submit(wr,/'
mutate en12_drain       submit   's/elsp.drain_hwsp((\*e).lay.hws_cpu, \&(\*e).csb)/elsp.drain(rd, wr, (*e).lay.base, \&(*e).csb)/'
mutate en12_fast_cmd    blt      's/CMD_XY_FAST_COPY_BLT: u64 = 0x50800008/CMD_XY_FAST_COPY_BLT: u64 = 0x54f00008/'
mutate en12_fast_rop    blt      's/copy_with(out, CMD_XY_FAST_COPY_BLT, DEPTH_32 | dst_pitch,/copy_with(out, CMD_XY_FAST_COPY_BLT, DEPTH_32 | ROP_SRC_COPY | dst_pitch,/'
mutate en12_flush_off   blt      's/PPHWSP_SCRATCH: u64 = 0xd0/PPHWSP_SCRATCH: u64 = 0xd4/'
mutate en12_flush_gtt   blt      's/^    put(out, 1, PPHWSP_SCRATCH)$/    put(out, 1, PPHWSP_SCRATCH | FLUSH_USE_GTT)/'
mutate en12_copy_gen9   blit     's/return blt.copy_fast(/return blt.copy(/'
mutate en12_flush_gen9  blit     's/tail = blt.flush12((\*b).buf + n \* 4)/tail = blt.flush((*b).buf + n * 4, (*b).scratch)/'
mutate en12_cls_domain  engclass 's/reset_domain: engregs.GRDOM_BLT_GEN11,/reset_domain: engregs.GRDOM_BLT,/'
mutate en12_cls_image   engclass 's/image: lrc.IMAGE_XCS12, ctx_bytes: lrc.CTX_BYTES, gen12: true/image: lrc.IMAGE_XCS, ctx_bytes: lrc.CTX_BYTES, gen12: true/'
mutate en12_cls_flag    engclass 's/gen12: true, class_id: lrc.CLASS_COPY/gen12: false, class_id: lrc.CLASS_COPY/'
mutate en12_pml4_link   ppgtt4   's/^    link(pml4, 0, pdp)$/    link(pml4, 0, scratch_pdp)/'
mutate en12_pdp_link    ppgtt4   's/^        link(pdp, n, ppgtt.pdp_phys(st, n))$/        link(pdp, n, ppgtt.pdp_phys(st, 0))/'
mutate en12_top_scratch ppgtt4   's/^    ppgtt.fill(pml4, ppgtt.pde_encode(scratch_pdp))$/    ppgtt.fill(pml4, 0)/'
mutate en12_pml4_slot   ppgtt4   's/CTX_PDP0_LDW: u64 = 51/CTX_PDP0_LDW: u64 = 50/'
mutate en12_audit_skip  ppgtt4   's/^        if entry((\*t).pml4, i) != want {/        if false {/'
mutate en12_pol_domain  blitpool 's/value == engregs.GRDOM_BLT_GEN11/(value \& engregs.GRDOM_BLT_GEN11) != 0/'
mutate en12_pol_sq      blitpool 's/off >= sq \&\& off < sq + engregs.ELSQ_PORTS \* ELSQ_PORT_BYTES/off == sq/'
mutate en12_pol_kick    blitpool 's/ || off == engregs.eng(engregs.BCS_BASE, engregs.RING_EXECLIST_CTL)$//'
mutate en12_pol_layout  blitpool 's/cls = engclass.bcs12()/cls = engclass.bcs()/'
mutate en12_ids         ids      's/^    return gen == GEN_TGL$/    return true/'
mutate en12_policy_tgl  nativepolicy 's/ || ids.uses_gen12_engines(gen)//'
mutate en12_bb_start_bit blt          's/CMD_MI_BATCH_BUFFER_START: u64 = 0x18800101/CMD_MI_BATCH_BUFFER_START: u64 = 0x18800001/'
mutate en12_arb_check  blt          's/CMD_MI_ARB_CHECK: u64 = 0x02800000/CMD_MI_ARB_CHECK: u64 = 0x02000000/'
mutate en12_spin_hi    blt          's/    put(out, 3, va >> 32)/    put(out, 3, 0)/'
mutate en12_strikes    enginehealth 's/MAX_STRIKES: u64 = 2/MAX_STRIKES: u64 = 3/'
mutate en12_strike_any enginehealth 's/    if r == engine.S_HUNG {/    if r != engine.S_OK {/'
mutate en12_dead_reset enginehealth 's/    return r == engine.S_DEAD_RESET || strikes >= MAX_STRIKES/    return strikes >= MAX_STRIKES/'
mutate en12_proven_eng nativepolicy 's/^    return gen == ids.GEN_TGL$/    return gen == ids.GEN_ADL/'
mutate en12_eng_safe   nativepolicy 's/    return default_active(vendor, device, fallback_armed, safe_boot) \&\& engines_default_on(vendor, device)/    return engines_default_on(vendor, device)/'
mutate en12_comp_net   nativepolicy 's/    return engines_default_active(vendor, device, fallback_armed, safe_boot) \&\& comp_default_on(vendor, device)/    return comp_default_on(vendor, device)/'
mutate en12_comp_any   nativepolicy 's/    return comp_gen_proven(ids.gen_x10(vendor, device))/    return true/'
mutate en12_cur_any    nativepolicy 's/    return cursor_gen_proven(ids.gen_x10(vendor, device))/    return true/'
mutate en12_cur_net    nativepolicy 's/    return default_active(vendor, device, fallback_armed, safe_boot) \&\& cursor_ddb_default_on(vendor, device)/    return cursor_ddb_default_on(vendor, device)/'
ORACLE=tools/intelgpu/cursor_fallback.fi
mutate cur_ctl_off     regs         's/CUR_CTL_A: u64 = 0x70080/CUR_CTL_A: u64 = 0x70084/'
mutate cur_base_off    regs         's/CUR_BASE_A: u64 = 0x70084/CUR_BASE_A: u64 = 0x70080/'
mutate cur_pos_off     regs         's/CUR_POS_A: u64 = 0x70088/CUR_POS_A: u64 = 0x7008c/'
mutate cur_ddb_off     regs         's/CUR_BUF_CFG_A: u64 = 0x7017c/CUR_BUF_CFG_A: u64 = 0x70140/'
mutate cur_ddb_zero    hwcursor     's/if end == 0 || end < start {/if end < start {/'
mutate cur_ddb_shift   hwcursor     's/DDB_END_SHIFT: u64 = 16/DDB_END_SHIFT: u64 = 15/'
mutate cur_ddb_dead    hwcursor     's/    if raw == regs.MMIO_DEAD {/    if false {/'
mutate cur_pipe_stride dispmap      's/return regs.CUR_CTL_A + g_pipe \* PIPE_STRIDE/return regs.CUR_CTL_A/'
mutate cur_dead_pipe   dispmap      's/if rd(PIPECONF_BASE + off) == regs.MMIO_DEAD || rd(regs.PLANE_CTL_1_A + off) == regs.MMIO_DEAD {/if false {/'
mutate cur_mode        hwcursor     's/MODE_64_ARGB: u64 = 0x27/MODE_64_ARGB: u64 = 0x07/'
mutate cur_x_sign      hwcursor     's/POS_X_SIGN: u64 = 0x8000/POS_X_SIGN: u64 = 0x4000/'
mutate cur_y_sign      hwcursor     's/POS_Y_SIGN: u64 = 0x80000000/POS_Y_SIGN: u64 = 0x40000000/'
mutate cur_clamp       hwcursor     's/if m > POS_MAG_MASK {/if false {/'
mutate cur_align       hwcursor     's/(ggtt_off \& BASE_ALIGN_MASK) == 0/true/'
mutate cur_arm_order   hwcursor     's/wr(dispmap.cur_pos(), encode_pos(x, y))/wr(dispmap.cur_base(), ggtt_off)/'
mutate cur_verify      hwcursor     's/if (ctl \& MODE_MASK) != MODE_64_ARGB || (base \& BASE_ADDR_MASK) != ggtt_off {/if false {/'
mutate cur_dead_pre    hwcursor     's/if rd(dispmap.cur_ctl()) == regs.MMIO_DEAD {/if false {/'
mutate cur_allowlist   hwcursor     's/return off == dispmap.cur_ctl() || off == dispmap.cur_base() || off == dispmap.cur_pos()/return true/'
mutate flip_dead_pre   flip         's/if rd(dispmap.plane_surflive()) == MMIO_DEAD {/if false {/'
mutate flip_dead_poll  flip         's/if raw == MMIO_DEAD {/if false {/'
mutate dbuf_dead_setup dbuf         's/if raw == flip.MMIO_DEAD {/if false {/'
mutate bb_dead_fast    backbuf      's/if r == dbuf.D_MMIO_DEAD {/if false {/'
mutate fb_dead_chk     fallback     's/return val == regs.MMIO_DEAD/return false/'
mutate fb_cur_map      fallback     's/if code == hwcursor.C_MMIO_DEAD {/if false {/'
ORACLE=tools/intelgpu/spin.fi
mutate spin_cap_loose  spin         's/if spins >= cap {/if spins >= cap + 7 {/'
mutate spin_wrong_code spin         's/            return W_CLOCK_STALLED/            return W_ELAPSED/'
ORACLE=tools/intelgpu/cohprobe.fi
mutate coh_verdict_or    cohprobe 's/if write_ok == 1 \&\& read_ok == 1 {/if write_ok == 1 || read_ok == 1 {/'
mutate coh_write_uc      cohprobe 's/(\*ops).fill_wb(0, 0, SMALL, SMALL, COLOR_ENGINE)/(*ops).fill_uc(0, 0, SMALL, SMALL, COLOR_ENGINE)/'
mutate coh_no_dirty_write cohprobe 's/let _dirty_w: u64 = (\*ops).fill_cpu(0, 0, SMALL, SMALL, COLOR_CPU)/let _dirty_w: u64 = 0/'
mutate coh_no_dirty_read cohprobe 's/let _dirty_r: u64 = (\*ops).fill_cpu(0, 0, SMALL, SMALL, COLOR_CPU)/let _dirty_r: u64 = 0/'
mutate coh_pat_idx       cohprobe 's/PAT_INDEX_WB_PTE: u64 = 4/PAT_INDEX_WB_PTE: u64 = 3/'
mutate coh_pat_type      cohprobe 's/PAT_MEMTYPE_WB: u64 = 3/PAT_MEMTYPE_WB: u64 = 1/'
mutate coh_be_inverted   cohprobe 's/if (\*engine)\[i\] < (\*cpu)\[i\] {/if (*engine)[i] > (*cpu)[i] {/'
mutate coh_stale_skip    cohprobe 's/return (\*ops).flush(0, y1, x2, y2) == 0/return true/'
mutate coh_one_sample    cohprobe 's/if classify((\*ops).read_px(last, y0)) != first || classify((\*ops).read_px(0, y0 + last)) != first {/if false {/; s/if classify((\*ops).read_px(last, y0 + last)) != first || classify((\*ops).read_px(half, y0 + half)) != first {/if false {/'
mutate coh_status_ok     cohprobe 's/(\*res).status = ST_ENGINE/(*res).status = ST_OK/'
ORACLE=tools/intelgpu/comppolicy.fi
mutate cp_threshold_gt   comppolicy 's/if w \* h < min_px {/if w * h <= min_px {/'
mutate cp_inside_x       comppolicy 's/return w <= screen_w - x \&\& h <= screen_h - y/return w <= screen_w \&\& h <= screen_h - y/'
mutate cp_band           comppolicy 's/if band_lo != 0 {/if band_lo == 0xffffffffffffffff {/'
mutate cp_overlap        comppolicy 's/if !blt.rects_disjoint(dx, dy, dx + w, dy + h, sx, sy, sx + w, sy + h) {/if false {/'
mutate cp_src_inside     comppolicy 's/if !inside(screen_w, screen_h, sx, sy, w, h) {/if false {/'
mutate cp_wb_unproven    comppolicy 's/if wants_wb \&\& probe_coherent {/if wants_wb {/'
mutate cp_empty          comppolicy 's/if w == 0 || h == 0 || x >= screen_w || y >= screen_h {/if x >= screen_w || y >= screen_h {/'
ORACLE=tools/intelgpu/rcspool12.fi
mutate r12p_ctx_pages      rcspool12 's/const CMD_AT: u64 = 0x10000/const CMD_AT: u64 = 0xf000/'
mutate r12p_class_bcs      rcspool12 's/engine.layout_new(engclass.rcs12(),/engine.layout_new(engclass.bcs12(),/'
mutate r12p_batch_end      rcspool12 's/octets.st32(buf, n \* DWORD, micmd.MI_BATCH_BUFFER_END_GEN11)/octets.st32(buf, n * DWORD, micmd.MI_NOOP)/'
mutate r12p_store_addr     rcspool12 's/(n + 1) \* DWORD, scratch_va \& 0xffffffff)/(n + 1) * DWORD, (scratch_va + 4) \& 0xffffffff)/'
mutate r12p_reset_bit      rcspool12 's/return off == engregs.GDRST \&\& value == engregs.GRDOM_RENDER/return off == engregs.GDRST \&\& value == engregs.GRDOM_BLT_GEN11/'
mutate r12p_l3alloc         rcspool12 's/const L3ALLOC_TGL: u64 = 0x200/const L3ALLOC_TGL: u64 = 0xb0000040/'
mutate r12p_allow_gt       rcspool12 's/if off == engregs.FORCEWAKE_RENDER {/if off == engregs.FORCEWAKE_GT {/'
mutate r12p_magic_zero     rcspool12 's/const MAGIC: u64 = 0x5243530a/const MAGIC: u64 = 0/'
mutate r12p_start_ppgtt    micmd 's/        h = h | MI_BB_PPGTT/        h = h/'
mutate r12p_csb_allow      rcspool12 's/if off == engregs.eng(base, engregs.RING_CSB_PTR) {/if off == engregs.eng(base, engregs.RING_RESET_CTL) + 4 {/'
mutate r12p_publish_bcs    rcspool12 's/return off == engregs.eng(engregs.RCS_BASE, engregs.RING_EXECLIST_CTL)/return off == engregs.eng(engregs.BCS_BASE, engregs.RING_EXECLIST_CTL)/'
mutate r12p_snippet_overlap rcspool12 's/const SNIPPET_AT: u64 = 0x100/const SNIPPET_AT: u64 = 0x10/'
mutate r12p_publish_short  rcspool12 's/const PUBLISH_BYTES: u64 = 0x4000/const PUBLISH_BYTES: u64 = 0x2000/'
ORACLE=tools/intelgpu/rcsflow12.fi
mutate r12f_csb_denied     rcspool12 's/if off == engregs.eng(base, engregs.RING_CSB_PTR) {/if off == engregs.eng(base, engregs.RING_RESET_CTL) + 4 {/'
mutate r12f_no_ppgtt_bit   micmd 's/        h = h | MI_BB_PPGTT/        h = h/'
mutate r12f_reset_domain   engclass 's/base: engregs.RCS_BASE, reset_domain: engregs.GRDOM_RENDER,/base: engregs.RCS_BASE, reset_domain: engregs.GRDOM_BLT_GEN11,/'
mutate r12f_forcewake_gt   engclass 's/fw_req: engregs.FORCEWAKE_RENDER, fw_ack: engregs.FORCEWAKE_ACK_RENDER,/fw_req: engregs.FORCEWAKE_GT, fw_ack: engregs.FORCEWAKE_ACK_GT,/'
mutate r12f_class_copy     engclass 's/gen12: true, class_id: 0$/gen12: true, class_id: 3/'
mutate r12f_batch_end      rcspool12 's/octets.st32(buf, n \* DWORD, micmd.MI_BATCH_BUFFER_END_GEN11)/octets.st32(buf, n * DWORD, 0x12345678)/'
mutate r12f_store_ggtt     rcspool12 's/octets.st32(buf, n \* DWORD, micmd.store_dword_ggtt())/octets.st32(buf, n * DWORD, micmd.store_dword_ggtt() \& ~micmd.MI_USE_GGTT)/'
mutate r12f_pc_fence       submit    's/if is_gen12_rcs(e) {/if false {/'
mutate r12f_pipe_magic     rcspool12 's/const PIPE_MAGIC: u64 = 0x50495045/const PIPE_MAGIC: u64 = 0/'
ORACLE=tools/intelgpu/mocs12.fi
mutate m12_uc_val          mocs12    's/const LE_UC: u64 = 0x000005/const LE_UC: u64 = 0x000001/'
mutate m12_l3_wb           mocs12    's/const L3_WB: u64 = 0x30/const L3_WB: u64 = 0x10/'
mutate m12_field_shift     mocs12    's/return (idx \& IDX_MASK) << 1/return idx \& IDX_MASK/'
mutate m12_fw_gt           mocs12    's/engregs.FORCEWAKE_GT, engregs.FORCEWAKE_ACK_GT/engregs.FORCEWAKE_RENDER, engregs.FORCEWAKE_ACK_RENDER/'
mutate m12_allow_any       mocs12    's/return value == control(idx)/return true/'
ORACLE=tools/intelgpu/pipe12.fi
mutate p12_header          pipe12    's/const HEADER: u64 = 0x7a000004/const HEADER: u64 = 0x7a000003/'
mutate p12_hdc_bit         pipe12    's/const PC0_HDC_PIPELINE_FLUSH: u64 = 0x200/const PC0_HDC_PIPELINE_FLUSH: u64 = 0/'
mutate p12_depth_stall     pipe12    's/const PC1_DEPTH_STALL: u64 = 0x2000/const PC1_DEPTH_STALL: u64 = 0/'
mutate p12_qw_align        pipe12    's/if (ggtt_va \& QWORD_ALIGN_MASK) != 0 {/if false {/'
mutate p12_ggtt_bit        pipe12    's/const PC1_GLOBAL_GTT: u64 = 0x1000000/const PC1_GLOBAL_GTT: u64 = 0/'
ORACLE=tools/intelgpu/rcsparse12.fi
mutate rp12_sba_len        rcsparse12 's/if class == CLASS_STATE_BASE \&\& subop == 0x01 { return 22 }/if class == CLASS_STATE_BASE \&\& subop == 0x01 { return 19 }/'
mutate rp12_sba_client     rcsparse12 's/return class == CLASS_STATE_BASE || (class == CLASS_3D_B \&\& subop == 0x19)/return false/'
mutate rp12_pc_client      rcsparse12 's/const PC_CLIENT_FORBID: u64 = 0x0120c000/const PC_CLIENT_FORBID: u64 = 0/'
mutate rp12_pc_align       rcsparse12 's/if (octets.ld32(batch, (at + 2) \* DWORD) \& QWORD_ALIGN_MASK) != 0 {/if false {/'
mutate rp12_vb_mod         rcsparse12 's/return actual >= 5 \&\& ((actual - 1) % 4) == 0/return actual >= 5/'
ORACLE=tools/intelgpu/rcs3d12.fi
mutate d3_cull_both        rcs3d12   's/const RASTER_CULL_NONE: u64 = 1 << 16/const RASTER_CULL_NONE: u64 = 0/'
mutate d3_sample_zero      rcs3d12   '/p = put(b, p, H_SAMPLE_MASK)/{n;s/put(b, p, 1)/put(b, p, 0)/}'
mutate d3_ps_invalid       rcs3d12   's/const PS_EXTRA_VALID: u64 = 1 << 31/const PS_EXTRA_VALID: u64 = 0/'
mutate d3_blend_off        rcs3d12   's/const BLEND_ENTRY_ALPHA_OVER: u64 = (1 << 31)/const BLEND_ENTRY_ALPHA_OVER: u64 = (0 << 31)/'
mutate d3_rss_format       rcs3d12   's/(192 << 18)/(193 << 18)/'
mutate d3_stats_clip_off   rcs3d12   's/const CLIP_STATISTICS_ENABLE: u64 = 1 << 10/const CLIP_STATISTICS_ENABLE: u64 = 0/'
mutate d3_stats_wm_off     rcs3d12   's/const WM_STATISTICS_ENABLE: u64 = 1 << 31/const WM_STATISTICS_ENABLE: u64 = 0/'
mutate d3_pattern_zero     rcs3d12   's/const SAMPLE_PATTERN_DW8_1X: u64 = 0x00880000/const SAMPLE_PATTERN_DW8_1X: u64 = 0/'
mutate d3_census_off       rcs3d12   's/if pixel_at(arena_cpu, x, y) != BG_COLOR {/if pixel_at(arena_cpu, x, y) != BG_COLOR \&\& x < 20 {/'

ORACLE=tools/intelgpu/rcs3dvar12.fi
mutate v_unorm_bit         rcs3dvar12 's/const RSS_DW1_UNORM_PATH: u64 = 1 << 31/const RSS_DW1_UNORM_PATH: u64 = 1 << 30/'
mutate v_rw_bit            rcs3dvar12 's/const RSS_DW0_RW_CACHE: u64 = 1 << 8/const RSS_DW0_RW_CACHE: u64 = 1 << 9/'
mutate v_pool_keep         rcs3dvar12 's/octets.st32(batch_cpu, (at + i) \* DWORD, micmd.MI_NOOP)/octets.st32(batch_cpu, (at + i) * DWORD, 1)/'
mutate v_all_flags         rcs3dvar12 's/const V_ALL: u64 = 31/const V_ALL: u64 = 15/'
mutate v_wa_chicken1       rcspool12  's/const COMMON_SLICE_CHICKEN1_RHWO_OFF: u64 = 0x40004000/const COMMON_SLICE_CHICKEN1_RHWO_OFF: u64 = 0x00004000/'
mutate v_wa_count          rcspool12  's/const START_3D_WA_DWORDS: u64 = 14/const START_3D_WA_DWORDS: u64 = 12/'
mutate v_hdr_kernel        rcseu12    's/put_insn(dst, 0, 0x80030061, 0x7b050220/put_insn(dst, 0, 0x80030061, 0x7b050221/'

ORACLE=tools/intelgpu/oracle.fi

GPUEU_BIN=${GPUEU_BIN:-/root/jarvis/data/gpueu/bin}
if [ -x "$GPUEU_BIN/brw_asm" ] && [ -x "$GPUEU_BIN/brw_disasm" ]; then
    for src in tools/gpueu/kernels/*.asm; do
        name=$(basename "$src" .asm)
        if bash tools/gpueu/asm.sh "$src" > "$T/eu-$name.hex" 2> "$T/eu-$name.err"; then
            ok "eu kernel $name assembles and disassembles without invalid instructions"
        else
            bad "eu kernel $name does not assemble"; head -3 "$T/eu-$name.err"
        fi
        cmp -s "$T/eu-$name.hex" "tools/gpueu/kernels/$name.hex" \
            && ok "eu kernel $name matches the frozen words" || bad "eu kernel $name differs from the frozen words"
    done
    printf 'bogus(8) g1<1>F\n' > "$T/eu-bad.asm"
    bash tools/gpueu/asm.sh "$T/eu-bad.asm" > /dev/null 2>&1 \
        && bad "control eu_bad: a broken kernel was accepted" || ok "control eu_bad: a broken kernel is refused"
    sed 's/0x3f800000F/0x3f800001F/' tools/gpueu/kernels/ps_solid.asm > "$T/eu-mut.asm"
    bash tools/gpueu/asm.sh "$T/eu-mut.asm" 2>/dev/null | cmp -s - tools/gpueu/kernels/ps_solid.hex \
        && bad "control eu_mut: a changed immediate keeps the frozen words" || ok "control eu_mut: a changed immediate changes the words"
    GPUEU_GEN=skl bash tools/gpueu/asm.sh tools/gpueu/kernels/ps_solid.tgl.asm 2>/dev/null | cmp -s - tools/gpueu/kernels/ps_solid.tgl.hex \
        && bad "control eu_gen: the Gen9 platform keeps the Tiger Lake words" || ok "control eu_gen: the platform changes the words (or refuses the kernel)"
    sed 's/ @1 EOT/ EOT/' tools/gpueu/kernels/ps_solid.tgl.asm > "$T/eu-swsb.asm"
    bash tools/gpueu/asm.sh "$T/eu-swsb.asm" 2>/dev/null | cmp -s - tools/gpueu/kernels/ps_solid.tgl.hex \
        && bad "control eu_swsb: dropping the dependency annotation keeps the words" || ok "control eu_swsb: the send's dependency annotation is part of the words"
    python3 -c "
import pathlib, re
src = pathlib.Path('lib/gpu/intel/rcseu12.fi').read_text()
for fn, hexp in (('write_ps_solid', 'tools/gpueu/kernels/ps_solid.tgl.hex'), ('write_ps_blend', 'tools/gpueu/kernels/ps_blend.tgl.hex'),
                 ('write_ps_solid_header', 'tools/gpueu/kernels/ps_solid_hdr.tgl.hex')):
    body = src.split('fn ' + fn)[1].split('\\n}')[0]
    got = [int(x, 16) for x in re.findall(r'0x[0-9a-fA-F]{8}', body)]
    want = [int(x, 16) for x in re.findall(r'0x[0-9a-fA-F]{8}', pathlib.Path(hexp).read_text())]
    assert got == want, f'{fn}: {got} != {want}'
" && ok "rcseu12: frozen Tiger Lake EU kernel words match ps_solid.tgl.hex, ps_blend.tgl.hex and ps_solid_hdr.tgl.hex" || bad "rcseu12: EU kernel words differ from frozen hex"
    python3 -I tools/gpueu/genxml_packets.py --check tools/gpueu/packets12.tsv > "$T/genxml.txt" 2>&1 \
        && ok "genxml: the MI headers the repo runs on silicon equal the Tiger Lake packet table ($(grep -c '^OK' "$T/genxml.txt") headers)" \
        || { bad "genxml: a repo header differs from the packet table"; sed -n 's/^FAIL /  FAIL  genxml: /p' "$T/genxml.txt"; }
    sed 's/^MI_BATCH_BUFFER_END\t1\t0x05000000/MI_BATCH_BUFFER_END\t1\t0x05000001/' tools/gpueu/packets12.tsv > "$T/packets-mut.tsv"
    python3 -I tools/gpueu/genxml_packets.py --check "$T/packets-mut.tsv" > /dev/null 2>&1 \
        && bad "control genxml_mut: a changed header keeps the check green" || ok "control genxml_mut: a changed header turns the check red"
else
    printf '  SKIP  eu toolchain (brw_asm, brw_disasm: tools/gpueu/build_brw_asm.sh) not found in %s\n' "$GPUEU_BIN"
fi

# The engine may only take a rectangle that the compositor composes into its surface; checking where the present
# copies to (fb.draw_base) drew pixels the next present overwrote.
grep -q "fb.draw_at(state) == igflip.back_addr()" kernel/drv/gpu/intel/igcomp.fi \
    && ! grep -v '^ *//' kernel/drv/gpu/intel/igcomp.fi | grep -q "fb.draw_base" \
    && ok "comp hook draws into the composed surface only" \
    || bad "comp hook does not test the composed surface (fb.draw_at)"

echo "INTELGPU: $pass passed, $fail failed"
[ "$fail" = 0 ]
