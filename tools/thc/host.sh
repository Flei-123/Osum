#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Host part of the thc gate: lib/thc against the Python model, mutants, kernel constant parity.
# Expects: pass/fail counters, ok/bad helpers and $D (scratch dir) from run.sh.
. tools/lib/firnenv.sh

stage_lib() {
    rm -rf "$1"; mkdir -p "$1"; cp -r lib/. "$1/"
}

build_oracle() { # libdir out
    FIRNLIB="$1" "$FIRNC" tools/thc/oracle.fi -o "$2" 2> "$D/build.err"
}

mutant() { # [libname/]file-under-lib sed-expr description (libname defaults to thc)
    local rel=$1
    case "$rel" in */*) ;; *) rel="thc/$rel" ;; esac
    stage_lib "$D/mut"
    sed -i "$2" "$D/mut/$rel"
    if cmp -s "lib/$rel" "$D/mut/$rel"; then bad "mutant did not change the source: $3"; return; fi
    if build_oracle "$D/mut" "$D/mut.bin" && ! python3 -I tools/thc/oracle.py "$D/mut.bin" > /dev/null 2>&1; then
        ok "mutant caught: $3"
    else
        bad "mutant survived: $3"
    fi
}

host_oracle() {
    if build_oracle "$(pwd)/lib" "$D/oracle.bin"; then ok "tools/thc/oracle.fi builds against lib/thc"; else bad "oracle build"; head -20 "$D/build.err"; return; fi
    python3 -I tools/thc/oracle.py "$D/oracle.bin" > "$D/oracle.out" 2>&1
    pass=$((pass + $(grep -c '^  OK' "$D/oracle.out"))); fail=$((fail + $(grep -c '^  FAIL' "$D/oracle.out")))
    grep -v '^  OK' "$D/oracle.out"
}

host_constants() {
    local name
    for name in TOUCH_TIP TOUCH_PEN TOUCH_IN_RANGE TOUCH_BARREL TOUCH_ERASER PRESSURE_SHIFT; do
        local k l
        k=$(grep -m1 "^const $name: u64" kernel/bus/drvinput.fi)
        l=$(grep -m1 "^const $name: u64" lib/thc/thcipts.fi)
        if [ -n "$k" ] && [ "$k" = "$l" ]; then ok "$name equals kernel/bus/drvinput.fi"; else bad "$name differs from drvinput ($k | $l)"; fi
    done
}

host_mutants() {
    mutant thcregs.fi 's/LTR_SCALE_SHIFT_BITS: u64 = 5/LTR_SCALE_SHIFT_BITS: u64 = 4/' "LTR scale step 32 -> 16"
    mutant thcregs.fi 's/if (rd32(mmio, off) & mask) == val {/if true {/' "wait32 never times out"
    mutant thcregs.fi 's/wr32(mmio, off + 4, v >> 32)/wr32(mmio, off + 4, v \& 0xFFFFFFFF)/' "64-bit write repeats the low dword"
    mutant thcregs.fi 's/| (7 << 20) | (1 << 23)$/| (7 << 20)/' "SPI config mask forgets the clkdiv8 bit"
    mutant thcregs.fi 's/clkdiv <= 7 \&\&/clkdiv <= 8 \&\&/' "SPI clkdiv 8 accepted"
    mutant thcregs.fi 's/0x98D0, 0x98D1, 0xA0D0, 0xA0D1/0x98D0, 0x98D1, 0xA0D2, 0xA0D1/' "a0d0 missing from the id list"
    mutant thccfg.fi 's/\& 0x3FFF) + 1) << 6/\& 0x3FFF) + 1) << 5/' "RX size unit 32 bytes"
    mutant thccfg.fi 's/CFG_DEVICE_ID_TIC: u64 = 0x43495424/CFG_DEVICE_ID_TIC: u64 = 0x43495425/' "wrong device id marker"
    mutant thccfg.fi 's/w = w | TOUCH_ENABLE | TOUCH_POWER_ACTIVE/w = w | TOUCH_ENABLE/' "touch enable without power state"
    mutant thccfg.fi 's/if (spi \& SPI_SUPPORTS_QUAD) != 0 {/if false {/' "quad read mode never used"
    mutant thcdma.fi 's/size = size | PRD_END/size = size | 0/' "last RX PRD without END flag"
    mutant thcdma.fi 's/if (size \& PRD_SIZE_MASK) != PRD_PAGE {/if false {/' "truncated PRD accepted"
    mutant thcdma.fi 's/if ((received \/ NUM_RX_BUF) \& 1) != 0 {/if ((received \/ NUM_RX_BUF) \& 1) == 0 {/' "ring lap parity inverted"
    mutant thcdma.fi 's/return tail_wrap == (head_wrap ^ WRAP_FLAG)/return tail_wrap == head_wrap/' "ring empty test ignores the wrap flip"
    mutant thcdma.fi 's/if len != RX_HDR_BYTES + rx_frame_size(buf) {/if len < RX_HDR_BYTES + rx_frame_size(buf) {/' "oversized RX frame accepted"
    mutant thcdma.fi 's/let padded: u64 = (size + 3) \& (~3)/let padded: u64 = size/' "TX payload not padded to 4 bytes"
    mutant thchid.fi 's/rep_feat_bits\[i as usize\] == 8/rep_feat_bits[i as usize] >= 8/' "mode report may be wider than one byte"
    mutant thchid.fi 's/return (in_flags \& (F_SCAN_TIME | F_GESTURE)) == (F_SCAN_TIME | F_GESTURE)/return (in_flags \& (F_SCAN_TIME | F_GESTURE)) != 0/' "touch data needs only one of the two usages"
    mutant thcipts.fi 's/PRESSURE_MUL_1_51: u64 = 16/PRESSURE_MUL_1_51: u64 = 8/' "MPP 1.51 pressure scale"
    mutant thcipts.fi 's/emit(thcmem.ld16(s, 5), thcmem.ld16(s, 7)/emit(thcmem.ld16(s, 7), thcmem.ld16(s, 5)/' "MPP 1.0 x and y swapped"
    mutant thcipts.fi 's/if (state \& ST_CONTACT) != 0 || pressure16 > 0 {/if (state \& ST_CONTACT) != 0 {/' "tip ignores pressure (rubber mode)"
    mutant thcipts.fi 's/if px > PEN_MAX_X {/if px > 99999 {/' "x not clamped to the pen range"
    mutant ipts/iptsframe.fi 's/if at + SUB_HDR + size > end {/if at + SUB_HDR + size > end + 1000 {/' "report frame size not bounded"
    mutant ipts/iptsframe.fi 's/if depth > MAX_DEPTH {/if depth > 99 {/' "HID frame nesting not limited"
    mutant thchid.fi 's/touch_id_n < MAX_TOUCH_IDS {/touch_id_n < 1 {/' "only the first touch data report id is kept"
    mutant thcinit.fi 's/thcdma.NUM_RX_BUF - 1/thcdma.NUM_RX_BUF/' "RX ring announces 17 buffers"
    mutant thcinit.fi 's/head ^ thcdma.WRAP_FLAG/head/' "RX tail starts without the wrap flip (ring looks full)"
    mutant thcinit.fi 's/if head != 0 {/if false {/' "ring with a stale head accepted"
    mutant thcinit.fi 's/LTR_ACTIVE_NS: u64 = 50000/LTR_ACTIVE_NS: u64 = 5000/' "active LTR too low"
    mutant thcinit.fi 's/BOOT_CLKDIV: u64 = 2/BOOT_CLKDIV: u64 = 3/' "config read at the wrong SPI speed"
    mutant thcinit.fi 's/if size > thcregs.SPI_CMD_DATA_BYTES {/if size > 999 {/' "SPI command larger than the data window"
    mutant thcipts.fi 's/flags = flags | TOUCH_BARREL/flags = flags | TOUCH_ERASER/' "barrel button reported as eraser"
}
