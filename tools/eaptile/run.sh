#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate eaptile: the enterprise (802.1X) tile of the quick-settings Wi-Fi page in QEMU, light and dark at 100 % and
# 200 %. A fake enterprise network ("Corp-EAP", /etc/qsnetfake = "0e") opens the tile with method, user name,
# server-certificate policy and password; Connect without a login shows the 802.1X message (not the passphrase
# one); a full login is handed to wlanprofstore + `wlanctl connect --eap` and the network is then saved
# (the row offers Forget). The fake 8265 access point speaks no 802.1X, so the eapd verdict itself is covered by
# gate `eap` (hostapd), not here. Counter-proofs: the old message and a submit that stores nothing must go red.
#   bash tools/eaptile/run.sh [<outdir>]   (start through /root/jarvis/bin/heavy; photos stay in <outdir>)
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
export OSUM_TESTBED=on
OUT=${1:-}
if [ -z "$OUT" ]; then OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
mkdir -p "$OUT"
export DESIGNBUILD="${DESIGNBUILD:-$OUT/build}"
FIRMWARE_PATH=/lib/firmware/intel/iwlwifi/iwlwifi-8265-36.ucode
HALT_SECONDS=700
DISK_BLOCKS=114688
# qsnet box keys: first network row, password entry, Connect; nxenterprise: TTLS, user name, certificate "do not check".
KEY_ROW0=60; KEY_PW=41; KEY_CONNECT=42
# Wheel notches that bring password and Connect into view: at 200 % the list is short and 12 would run past them.
SCROLL_NOTCHES_1=12
SCROLL_NOTCHES_2=4
KEY_TTLS=9302; KEY_USER=9304; KEY_CA_NONE=9308
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  OK    $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; }

. tools/lib/firnenv.sh
mkdir -p "$OUT/blobs"
python3 -I tools/iwlfh/ref.py gen "$OUT/blobs" > "$OUT/blobs.log" 2>&1 || { bad "firmware reference blobs"; echo "EAPTILE: $pass passed, $fail failed"; exit 1; }
printf '0e' > "$OUT/fakecount"

write_script() { # <file> <scale>
    local notches="SCROLL_NOTCHES_$2"
    local SCROLL_NOTCHES=${!notches}
    {
        echo "warteauf 'taskbar: steht|taskbar: geom' || 120"; echo "warte 5"
        echo "taste meta_l-a"; echo "warteauf 'qs: open' || 30"; echo "warte 2"
        echo "klickauf qskachel1"
        echo "warteauf 'qsnet: page open' || 30"
        echo "warteauf 'qsnet: state=[0-9]+ kind=[0-9]+ rows=[1-9]' || 150"; echo "warte 4"
        echo "klickauf qsnetkey$KEY_ROW0"; echo "warte 3"; echo "foto open"
        # The tile is taller than the flyout page: wheel down to reach the password entry and Connect.
        echo "rad -$SCROLL_NOTCHES"; echo "warte 2"; echo "foto bottom"
        echo "klickauf qsnetkey$KEY_CONNECT"; echo "warte 2"; echo "foto missing"
        echo "rad $SCROLL_NOTCHES"; echo "warte 2"
        echo "klickauf qsnetkey$KEY_TTLS"; echo "warte 1"
        echo "klickauf qsnetkey$KEY_CA_NONE"; echo "warte 1"
        echo "klickauf qsnetkey$KEY_USER"; echo "tippe alice@htl.test"; echo "warte 1"; echo "foto filled"
        echo "rad -$SCROLL_NOTCHES"; echo "warte 2"
        echo "klickauf qsnetkey$KEY_PW"; echo "tippe Sch00lpass"; echo "warte 1"
        echo "klickauf qsnetkey$KEY_CONNECT"
        echo "warteauf 'qsnet: eap connect=[01]' || 30"; echo "warte 1"
        echo "klickauf qsnetkey$KEY_ROW0"; echo "warte 1"; echo "foto saved"
        echo "warteauf 'wlan: auto retry' || 15"
        # The fake AP never answers 802.1X: after the wait the new profile is dropped and the form returns with the user name.
        echo "warteauf 'qsnet: login form back' || 90"; echo "warte 1"; echo "foto failed"
        echo "monitor quit"
    } > "$1"
}

# run_case <out-dir> <mode> <scale> [extra-mkfs-entry]
run_case() {
    local dir=$1 mode=$2 scale=$3 extra_entry=${4:-} res=1280x800
    [ "$scale" != 1 ] && res=1920x1080
    mkdir -p "$dir"
    write_script "$dir/script.txt" "$3"
    local mkfs_extra="/lib/firmware/ /lib/firmware/intel/ /lib/firmware/intel/iwlwifi/ $FIRMWARE_PATH=$OUT/blobs/v7.bin /etc/qsnetfake=$OUT/fakecount"
    [ -n "$extra_entry" ] && mkfs_extra="$mkfs_extra $extra_entry"
    AUDIT_PROC=1 AUDIT_DISK_BLOCKS=$DISK_BLOCKS AUDIT_MKFS_EXTRA="$mkfs_extra" \
        bash tools/design/audit.sh "$dir" accel=kvm uitrace=yes fs=an extra="iwlfhtest iwlfhbind" \
        progs="desktop taskbar settings launcher explorer edit sh echo ls cat theme wlanctl" \
        uiscale=$scale mode=$mode res="$res" halt=$HALT_SECONDS drehbuch="$dir/script.txt" > "$dir.audit.log" 2>&1
}

# judge <dir> <label>: prints OK/FAIL lines; returns the number of failed stages
judge() {
    local dir=$1 label=$2 stage line red=0
    if [ ! -s "$dir/serial.txt" ]; then bad "$label: no serial output"; return 1; fi
    for stage in open bottom missing saved; do
        if [ ! -f "$dir/$stage.ppm" ]; then bad "$label: no $stage picture"; red=$((red+1)); continue; fi
        if line=$(python3 -I tools/eaptile/check.py "$stage" "$dir/$stage.ppm"); then ok "$label, $stage: $line"; else bad "$label, $stage: $line"; red=$((red+1)); fi
    done
    if grep -aq 'qsnet: eap connect=1' "$dir/serial.txt"; then ok "$label: the login was stored and the join started (qsnet: eap connect=1)"; else bad "$label: no 'qsnet: eap connect=1' line"; red=$((red+1)); fi
    if grep -aq 'wlan: auto retry' "$dir/serial.txt"; then
        ok "$label: wlanctl wrote /etc/wlan.conf + /etc/wlan.eap (kernel left no-conf -> auto retry)"
    else
        bad "$label: kernel never left no-conf (wlanctl did not write /etc/wlan.conf)"
        red=$((red+1))
    fi
    if grep -aq 'qsnet: new profile dropped' "$dir/serial.txt"; then ok "$label: the failed new 802.1X network is not kept as a profile"; else bad "$label: the failed new 802.1X network stayed saved"; red=$((red+1)); fi
    if grep -aq 'qsnet: login form back, user kept' "$dir/serial.txt"; then ok "$label: the login form returned with the user name still filled in"; else bad "$label: no login form with the kept user name after the failed join"; red=$((red+1)); fi
    local c; c=$(grep -acE 'CRASH|EXCEPTION' "$dir/serial.txt" 2>/dev/null; true)
    [ "${c:-0}" = 0 ] || { bad "$label: crash lines $c"; red=$((red+1)); }
    return $red
}

# EAPTILE_CASES="light1 dark2" and EAPTILE_NO_MUTANTS=1 narrow a debugging run.
CASES=${EAPTILE_CASES:-"light1 light2 dark1 dark2"}
for case in $CASES; do
    mode=${case%[0-9]}; scale=${case#$mode}
    run_case "$OUT/$mode$scale" $mode $scale
    judge "$OUT/$mode$scale" "$mode, scale $scale"
done

# Counter-proofs build only a mutated taskbar.elf (which hosts qs/qsnet) and swap /bin/taskbar on disk,
# avoiding a full kernel + userland rebuild per mutant.
mutant() { # <name> <rel-path-below-kernel/user> <sed expression> <label>
    local mdir="$OUT/m_$1"
    mkdir -p "$mdir"
    cp -a kernel/user "$mdir/user"
    sed -i "$3" "$mdir/user/$2"
    if cmp -s "kernel/user/$2" "$mdir/user/$2"; then bad "counter-proof $1: the mutation changed nothing"; return; fi
    if ! "$FIRNC" -c "$mdir/user/taskbar.fi" -o "$mdir/taskbar.o" > "$mdir/cc.log" 2>&1 \
       || ! ld -T kernel/user/user.ld --defsym=USER_ENTRY="_F0.u_start" -o "$mdir/taskbar.elf" "$mdir/taskbar.o" 2>>"$mdir/cc.log"; then
        bad "counter-proof $1: mutated taskbar does not build ($(head -3 "$mdir/cc.log" | tr '\n' ' '))"
        rm -rf "$mdir"
        return
    fi
    strip --strip-all "$mdir/taskbar.elf"
    run_case "$OUT/mut_$1" light 1 "/bin/taskbar=$mdir/taskbar.elf"
    if [ ! -s "$OUT/mut_$1/serial.txt" ]; then bad "counter-proof $1: no serial output"; rm -rf "$mdir"; return; fi
    local out
    out=$(judge "$OUT/mut_$1" "counter-proof $1" 2>&1)
    if echo "$out" | grep -q '^  FAIL'; then ok "counter-proof $1: $4 turns the gate red"; else bad "counter-proof $1: the broken tree still passes"; fi
    rm -rf "$mdir"
}
[ -n "${EAPTILE_NO_MUTANTS:-}" ] || mutant message qsnet/qsnpick.fi 's/qsnstbase.MSG_EAP_FIELDS/qsnbase.MSG_SHORT/' "the passphrase message for a missing user name"
[ -n "${EAPTILE_NO_MUTANTS:-}" ] || mutant keep qsnet/qsnpick.fi 's/    qsnbase.conn_new = !wlanprofstore.known(.*/    qsnbase.conn_new = false/' "a failed new network that stays saved"
[ -n "${EAPTILE_NO_MUTANTS:-}" ] || mutant store netexpand/nxenterprise.fi 's/    return wlanprofstore.connect_new_eap(.*/    return true/' "a submit that stores nothing"

echo "EAPTILE: $pass passed, $fail failed"
[ "$fail" = 0 ]
