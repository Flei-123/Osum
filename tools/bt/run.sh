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
printf 'import bt.hci\nimport bt.ble\nimport bt.l2cap\nimport bt.gatt\nimport bt.hog\nimport bt.lesmp\nimport bt.bond\nimport bt.intel\nimport bt.intelload\nimport bt.realtek\nimport bt.rtlpatch\nimport bt.session\nimport bt.bredr\nimport bt.bredrev\nimport bt.l2sig\nimport bt.l2chan\nimport bt.sdp\nimport bt.avdtp\nimport bt.avdtpcap\nimport bt.sbchdr\nimport bt.a2dprtp\nimport bt.smpsc\nfn main() -> i32 {\n    return 0\n}\n' > "$T/k.fi"
"$FIRNC" --profile=kernel -c "$T/k.fi" -o "$T/k.o" 2> "$T/k.err" && ok "lib compiles with --profile=kernel" || { bad "lib does not compile"; head -5 "$T/k.err"; }
for orc in oracle oracle_le oracle_gatt oracle_hog oracle_smp oracle_sc oracle_intel oracle_intelwsp oracle_realtek oracle_rtlpatch oracle_session oracle_uistate oracle_classic oracle_l2 oracle_sdp oracle_avdtp oracle_crowd; do
"$FIRNC" tools/bt/$orc.fi -o "$T/$orc" 2> "$T/o.err" && ok "$orc builds" || { bad "$orc does not build"; head -10 "$T/o.err"; }
if [ -x "$T/$orc" ]; then
    timeout 60 "$T/$orc" > "$T/out.txt" 2>&1
    rc=$?
    nok=$(grep -c '^OK' "$T/out.txt")
    nbad=$(grep -c '^FAIL' "$T/out.txt")
    sed -n "s/^FAIL /  FAIL  $orc: /p" "$T/out.txt"
    [ "$rc" = 0 ] && ok "$orc exits 0" || bad "$orc exit code $rc"
    [ "$nbad" = 0 ] && ok "$orc: no FAIL line" || bad "$orc: $nbad FAIL lines"
    [ "$nok" -ge 15 ] && ok "$orc: $nok promises OK (>= 15)" || bad "$orc: only $nok OK"
    pass=$((pass+nok))
fi
done
mutate() {
    local name=$1 file=$2 expr=$3 orc=${4:-oracle}
    local L="$T/lib-$name"
    mkdir -p "$L/bt"
    for d in lib/*; do
        [ "$(basename "$d")" = bt ] || ln -s "$ROOT/$d" "$L/$(basename "$d")"
    done
    for f in lib/bt/*.fi; do cp "$f" "$L/bt/"; done
    sed -i -e "$expr" "$L/bt/$file.fi"
    if cmp -s "lib/bt/$file.fi" "$L/bt/$file.fi"; then bad "control $name: mutation changed nothing"; return; fi
    if ! FIRNLIB="$L" "$FIRNC" tools/bt/$orc.fi -o "$T/o-$name" 2>/dev/null; then bad "control $name: mutated oracle does not build"; return; fi
    local out nf rc
    out=$(timeout 20 "$T/o-$name" 2>&1)
    rc=$?
    nf=$(printf '%s\n' "$out" | grep -c '^FAIL')
    if [ "$nf" -gt 0 ] || [ "$rc" != 0 ]; then ok "control $name: oracle goes red (FAIL=$nf rc=$rc)"; else bad "control $name: oracle stays green on a broken lib"; fi
}
mutate count_bound hci 's/return plen >= 1 \&\& 1 + inq_count(ev) \* ENTRY_LEN <= plen/return true/'
mutate dedupe      hci 's/var idx: u64 = tab_find(tab, addr)/var idx: u64 = 0xFFFFFFFF/'
mutate addr_order  hci 's/let b: u64 = octets.ld8(addr, i)/let b: u64 = octets.ld8(addr, 5 - i)/'
mutate cap         hci 's/    if n < cap {/    if true {/'
mutate evict_keep   hci 's/if (rec_flags(rec) \& FLAG_KEEP) == 0 \&\& (victim/if (victim/' oracle_crowd
mutate evict_named  hci 's/        named = 1/        named = 0/' oracle_crowd
mutate evict_newest hci 's/|| key < best)/|| key > best)/' oracle_crowd
mutate evict_stamp  hci 's/octets.st32(rec, REC_SEEN, clock)/octets.st32(rec, REC_SEEN, 0)/' oracle_crowd
mutate evict_off    hci 's/    return tab_victim(tab, n)/    return NO_SLOT/' oracle_crowd
mutate evict_hid    hci 's/if cod_kind(cod) == KIND_INPUT {/if false {/' oracle_crowd
mutate rssi_sign   hci 's/return (v as i64) - 256/return v as i64/'
mutate cod_clobber hci 's/octets.st8(r, REC_COD + 2, cod >> 16)/octets.st32(r, REC_COD + 2, cod >> 16)/' oracle_le
mutate le_bound    ble 's/return 4 + 10 \* n + data_total(ev, n) <= 2 + hci.event_plen(ev)/return true/' oracle_le
mutate le_layout   ble 's/return ev + 4 + 2 \* report_count(ev) + 6 \* i/return ev + 4 + 2 * report_count(ev) + 6 * 0/' oracle_le
mutate le_rssi_at  ble 's/return octets.ld8(ev, 4 + 9 \* n + data_total(ev, n) + i)/return octets.ld8(ev, 4 + 9 * n + data_total(ev, n))/' oracle_le
mutate conn_mask   ble 's/return octets.ld16(ev, 4) \& HANDLE_MASK/return octets.ld16(ev, 4)/' oracle_le
mutate parse_order  ble 's/octets.st8(dst, 5 - k, hi \* 16 + lo)/octets.st8(dst, k, hi * 16 + lo)/' oracle_le
mutate le_flags    ble 's/flags = flags | hci.FLAG_RANDOM/flags = flags/' oracle_le
mutate le_uuid     ble 's/if octets.ld16(data, at + 2 + 2 \* k) == uuid {/if octets.ld16(data, at + 2) == uuid {/' oracle_le
mutate l2_len      l2cap 's/return octets.ld16(buf, 4) + L2CAP_HDR == plen/return true/' oracle_gatt
mutate l2_start    l2cap 's/if acl_pb(buf) != PB_START {/if false {/' oracle_gatt
mutate gatt_blob   gatt 's/if got < gattmem.mtu(g) - 1 {/if true {/' oracle_gatt
mutate gatt_secure gatt 's/if needs_security(code) {/if false {/' oracle_gatt
mutate gatt_pend   gatt 's/if att.err_op(pdu) != gattmem.pending(g) {/if false {/' oracle_gatt
mutate gatt_toomany gattmem 's/if n >= MAX_CHARS {/if false {/' oracle_gatt
mutate gatt_mapbig gatt 's/if have + got > gattmem.MAP_MAX {/if false {/' oracle_gatt
mutate hog_id      hog 's/octets.st8(dst, 0, rid)/octets.st8(dst, 0, 0)/' oracle_hog
mutate hog_scan    hog 's/        at = next$/        at = at + 1/' oracle_hog
mutate hog_dir     hog 's/ch_type(g, i) != gattmem.REPORT_INPUT/ch_type(g, i) == 9/' oracle_hog
mutate hog_ready   hog 's/ || gattmem.state(g) != gattmem.S_DONE//' oracle_hog
mutate smp_c1      smpcrypto 's/octets.st8(a, 0, iat)/octets.st8(a, 0, rat)/' oracle_smp
mutate smp_s1      smpcrypto 's/octets.copy(t, r2, 8)/octets.copy(t, r1, 8)/' oracle_smp
mutate smp_verify  lesmp 's/if !same16(t, s + O_SCONF) {/if false {/' oracle_smp
mutate smp_trunc   lesmp 's/octets.zero(s + O_STK + key_size(s), 16 - key_size(s))/octets.zero(s + O_STK, 0)/' oracle_smp
mutate smp_oob     lesmp 's/if octets.ld8(pdu, 2) != 0 {/if false {/' oracle_smp
mutate sc_f4_order smpsc 's/octets.copy(pm() + COORD_LEN, v, COORD_LEN)/octets.copy(pm() + COORD_LEN, u, COORD_LEN)/' oracle_sc
mutate sc_f5_len    smpsc 's/const F5_LENGTH_HI: u64 = 0x01/const F5_LENGTH_HI: u64 = 0x02/' oracle_sc
mutate sc_f5_key    smpsc 's/const F5_COUNTER_LTK: u64 = 1/const F5_COUNTER_LTK: u64 = 2/' oracle_sc
mutate sc_f5_salt   smpsc 's/0x6C, 0x88, 0x83, 0x91/0x6C, 0x88, 0x83, 0x90/' oracle_sc
mutate sc_f6_iocap  smpsc 's/octets.copy(pm() + at, iocap, IOCAP_LEN)/octets.copy(pm() + at, iocap, 2)/' oracle_sc
mutate sc_g2_tail   smpsc 's/    var i: u64 = 12/    var i: u64 = 0/' oracle_sc
mutate sc_ah_pad    smpsc 's/const AH_PAD: u64 = 13/const AH_PAD: u64 = 12/' oracle_sc
mutate bond_type   bond 's/if octets.ld8(e, E_ATYPE) != atype {/if false {/' oracle_smp
mutate bond_full   bond 's/if !used(buf, i) {/if true {/' oracle_smp
mutate sess_bond    session 's/if b != bond.NOT_FOUND {/if false {/' oracle_session
mutate sess_encok   session 's/let ok: bool = lesmp.enc_status(ev) == 0 \&\& lesmp.enc_on(ev)/let ok: bool = true/' oracle_session
mutate sess_handle  session 's/ || lesmp.enc_handle(ev) != handle(s)//' oracle_session
mutate sess_report  session 's/ss(s, S_REPLEN, r)/ss(s, S_REPLEN, 0)/' oracle_session
mutate sess_forget  session 's/bond.remove(bond_buf(s), i)/ss(s, S_AWAIT, 0)/' oracle_session
mutate sess_mapflag session 's/ss(s, S_FLAGS, sg(s, S_FLAGS) | F_MAP_READY)/ss(s, S_AWAIT, 0)/' oracle_session
mutate sess_keymiss  session 's/if lesmp.enc_status(ev) == HCI_KEY_MISSING {/if false {/' oracle_session
mutate sess_failkeep session 's/    if state(s) != ST_FAILED {/    if true {/' oracle_session
mutate sess_encflag  session 's/        ss(s, S_FLAGS, sg(s, S_FLAGS) | F_ENCRYPTED)/        ss(s, S_AWAIT, 0)/' oracle_session
mutate sess_clearfail session 's/    if state(s) == ST_FAILED {/    if false {/' oracle_session
mutate ui_needhid    uistate 's/ \&\& st_blehid != 0 {/ {/' oracle_uistate
mutate ui_needactive uistate 's/st_ble == BLE_ACTIVE \&\& //' oracle_uistate
mutate ui_filter     uistate 's/return dev_has_name(i) \&\& dev_is_le(i)/return true/' oracle_uistate
mutate ui_maxdevs   uistate 's/^const MAX_DEVS: u64 = 64/const MAX_DEVS: u64 = 24/' oracle_uistate
mutate ui_hidden    uistate 's/    return st_total - shown/    return 0/' oracle_uistate
mutate ui_mine       uistate 's/return dev_is_bonded(i) || dev_is_connected(i) || dev_is_connecting(i)/return dev_is_connected(i) || dev_is_connecting(i)/' oracle_uistate
mutate ui_bondline   uistate 's/d_flags\[slot as usize\] | F_BONDED | F_LE/d_flags[slot as usize]/' oracle_uistate
mutate intel_align intel 's/if len % ALIGN == 0 {/if len % ALIGN == 7 {/' oracle_intel
mutate intel_sig   intel 's/const SIG_OFF: u64 = 388/const SIG_OFF: u64 = 384/' oracle_intel
mutate intel_boot  intel 's/octets.st8(pp, 3, RESET_BOOT_OPTION)/octets.st8(pp, 3, 0)/' oracle_intel
mutate intel_state intelload 's/if hci.cc_status(ev) != 0 {/if false {/' oracle_intel
mutate intel_chunk intel 's/if len > CHUNK_MAX {/if false {/' oracle_intel
mutate intel_legacy intel 's/const LEGACY_PLATFORM: u64 = 0x37/const LEGACY_PLATFORM: u64 = 0x38/' oracle_intel
mutate intel_early intelload 's/if state(l) == L_PAYLOAD \&\& sub == SUB_LOADED {/if false {/' oracle_intel
mutate intel_bulk intel 's/return op == OP_SECURE_SEND/return false/' oracle_intel
mutate intel_canon intel 's/const LEGACY_HRP_CANON_FW_REVISION: u64 = 4/const LEGACY_HRP_CANON_FW_REVISION: u64 = 3/' oracle_intel
mutate intel_decimal intel 's/let digit: u64 = (v \/ div) % DIGITS_BASE/let digit: u64 = (v \/ div) % 16/' oracle_intel
mutate wsp_variant intel 's/const LEGACY_VARIANT_WSP: u64 = 0x0C/const LEGACY_VARIANT_WSP: u64 = 0x0D/' oracle_intelwsp
mutate wsp_revid   intel 's/const BOOT_DEV_REVID: u64 = 3/const BOOT_DEV_REVID: u64 = 4/' oracle_intelwsp
mutate wsp_cce     intel 's/return octets.ld8(hci.cc_result(ev), BOOT_LIMITED_CCE) == 0/return true/' oracle_intelwsp
mutate wsp_canon   intel 's/if canonical || revid == NOT_FOUND {/if revid == NOT_FOUND {/' oracle_intelwsp
mutate ui_leflag   uistate 's/d_flags\[slot as usize\] = d_flags\[slot as usize\] | F_LE/d_flags[slot as usize] = d_flags[slot as usize]/' oracle_uistate
mutate ui_bond     uistate 's/d_flags\[slot as usize\] = d_flags\[slot as usize\] | F_BONDED/d_flags[slot as usize] = d_flags[slot as usize]/' oracle_uistate
mutate ui_link     uistate 's/d_flags\[slot as usize\] = d_flags\[slot as usize\] | F_CONNECTED/d_flags[slot as usize] = d_flags[slot as usize]/' oracle_uistate
mutate ui_cmdcap   uistate 's/if cap < need {/if false {/' oracle_uistate
mutate br_pkttypes bredr 's/const PKT_TYPES_ACL: u64 = 0xCC18/const PKT_TYPES_ACL: u64 = 0xCC19/' oracle_classic
mutate br_keylen   bredrev 's/is_event(ev, EV_LINK_KEY_NOTIFY, 23)/is_event(ev, EV_LINK_KEY_NOTIFY, 1)/' oracle_classic
mutate br_name_cap bredrev 's/while i < limit \&\& i + 1 < cap {/while i < limit {/' oracle_classic
mutate l2_opt_bound l2sig 's/if at + OPT_HDR + len > end {/if false {/' oracle_l2
mutate l2_mtu_min  l2chan 's/if mtu != 0 \&\& mtu < l2sig.MTU_MIN {/if false {/' oracle_l2
mutate l2_psm      l2chan 's/return p == l2sig.PSM_SDP || p == l2sig.PSM_AVDTP/return true/' oracle_l2
mutate l2_disc_cid l2chan 's/if idx == NONE || remote_cid(tab, idx) != l2sig.disc_scid(pdu) {/if idx == NONE {/' oracle_l2
mutate sdp_de_bound sdpde 's/if len > end - at - hdr {/if false {/' oracle_sdp
mutate sdp_uuid32  sdpde 's/if len == 4 \&\& octets.ld16_be(buf, p) == 0 {/if false {/' oracle_sdp
mutate sdp_cont    sdp 's/if lists_len + 1 > end - lists {/if false {/' oracle_sdp
mutate sdp_error   sdp 's/if pdu_id(buf) == PDU_ERROR_RSP {/if false {/' oracle_sdp
mutate av_bitpool  avdtpcap 's/if lo < BITPOOL_MIN_FLOOR || lo > hi {/if false {/' oracle_avdtp
mutate av_rtp_ver  a2dprtp 's/ || (octets.ld8(buf, 0) >> 6) != 2//' oracle_avdtp
mutate av_rtp_tail a2dprtp 's/return at == n/return at <= n/' oracle_avdtp
mutate av_sbc_join sbchdr 's/sample_bits = blocks \* bp + sb/sample_bits = blocks * bp/' oracle_avdtp
mutate rtl_end     realtek 's/return idx | INDEX_END/return idx/' oracle_realtek
mutate rtl_wrap    realtek 's/% INDEX_WRAP_AT + 1/% INDEX_WRAP_AT/' oracle_realtek
mutate rtl_frag    realtek 's/const FRAG_LEN: u64 = 252/const FRAG_LEN: u64 = 250/' oracle_realtek
mutate rtp_ties    rtlpatch 's/sub_prio\[at as usize\] < prio/sub_prio[at as usize] <= prio/' oracle_rtlpatch
mutate rtp_eco     rtlpatch 's/eco == rom_version + 1/eco == rom_version/' oracle_rtlpatch
mutate rtp_key     rtlpatch 's/|| sec_key == key_id/|| true/' oracle_rtlpatch
mutate rtp_keyzero rtlpatch 's/opcode == SEC_SECURITY \&\& key_id != 0/opcode == SEC_SECURITY/' oracle_rtlpatch
mutate rtp_cut     rtlpatch 's/const TAIL_CUT: u64 = 7/const TAIL_CUT: u64 = 4/' oracle_rtlpatch
mutate rtl_rev     realtek 's/hci_rev == REV_8852B \&\& hci_ver == VER_8852AB/hci_rev == REV_8852B/' oracle_realtek
printf '\nBT: %d ok, %d fail\n' "$pass" "$fail"
[ "$fail" = 0 ]
