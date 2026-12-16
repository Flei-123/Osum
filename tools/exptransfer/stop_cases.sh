#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/exptransfer/stop_cases.sh -- sourced by stop.sh: the two ways a transfer does NOT run to the end.
#   1. Conflict dialog: pasting "pack" onto an existing /xferdst/pack asks (Replace / Rename / Skip / Cancel);
#      Esc must leave the destination untouched, Enter (= Replace) must bring the files over.
#   2. Cancel in the progress dialog: pause the job, press the Cancel button, the source must stay intact
#      and (copy) the destination must not hold a complete copy.
# Needs from the caller: ROOT, OUT, BUILD_SHARED, ok(), bad() and real_cases.sh (xfer_* helpers).

BIG_BYTES_MB=32

xfer_extra_conflict() {
    local seed=$1
    echo "$(xfer_mkfs_extra "$seed") /xferdst/pack/ /xferdst/pack/old.bin=$seed@0644"
}

xfer_extra_big() {
    local seed=$1 extra="/proc/ /xfersrc/ /xfersrc/pack/" f
    for f in $XFER_FILES; do
        extra="$extra /xfersrc/pack/$f=$seed@0644"
    done
    echo "$extra /xfersrc/pack/big.bin=$OUT/big.bin@0644 /xferdst/"
}

# Script: copy "pack" onto the existing folder, wait for the dialog, answer with <key>, then open the folder
# (the entry count of the listing is the proof, the guest disk is not written back after this path).
xfer_script_conflict() {
    local answer=$1
    xfer_script_to_dst ctrl-c
    cat <<EOF
marke explorer: conflict
taste ctrl-v
warteneu explorer: conflict || 60
warte 3
foto 01-conflict
taste $answer
warte 8
foto 02-after
klickauf ftabzeile0
warte 2
taste ret
warteauf explorer: cd /xferdst/pack n= || 60
warte 3
foto 03-inside
EOF
}

# Script: start the job, pause it as soon as the dialog is up (the job is still far from done), press Cancel.
xfer_script_cancel() {
    local clip_key=$1
    xfer_script_to_dst "$clip_key"
    cat <<EOF
taste ctrl-v
warteauf explorer: xfer geom key=540 || 120
taste p
warte 3
marke explorer: xfer act
klickauf xferkey540
warteneu explorer: xfer act || 30
warte 8
foto 01-after
EOF
}

# xfer_disk_size <case> <path>: size column of the disk listing, empty when the path is not there.
xfer_disk_size() {
    local listing
    listing=$(bash "$ROOT/tools/mkfsfi/mkfs.sh" list "$OUT/$1/disk.img" 2>/dev/null)
    awk -v p="$2" '$1 == p { print $2 }' <<< "$listing"
}

xfer_conflict_cases() {
    local rebuild=$1 name
    xfer_script_conflict esc > "$OUT/dreh-cfl-cancel.txt"
    xfer_script_conflict ret > "$OUT/dreh-cfl-replace.txt"
    XFER_EXTRA_FN=xfer_extra_conflict xfer_guest "$ROOT" cfl_cancel "$OUT/dreh-cfl-cancel.txt" "$rebuild"
    XFER_EXTRA_FN=xfer_extra_conflict xfer_guest "$ROOT" cfl_replace "$OUT/dreh-cfl-replace.txt" 0
    name=cfl_cancel
    if grep -aq 'explorer: conflict ' "$OUT/$name/serial.txt" 2>/dev/null; then ok "$name: the dialog came up"; else bad "$name: no 'explorer: conflict' line"; fi
    xfer_disk_has "$name" '^/xferdst/pack/old\.bin' "Esc: the old file is still there"
    xfer_disk_lacks "$name" '^/xferdst/pack/f[1-6]\.bin' "Esc: nothing was copied"
    xfer_disk_has "$name" '^/xfersrc/pack/f[1-6]\.bin' "Esc: the source is kept" 6
    name=cfl_replace
    if grep -aq 'explorer: conflict ' "$OUT/$name/serial.txt" 2>/dev/null; then ok "$name: the dialog came up"; else bad "$name: no 'explorer: conflict' line"; fi
    xfer_disk_has "$name" '^/xferdst/pack/f[1-6]\.bin' "Enter (Replace): the six files arrived" 6
    xfer_disk_has "$name" '^/xfersrc/pack/f[1-6]\.bin' "Enter (Replace): the source is kept" 6
}

xfer_cancel_cases() {
    local rebuild=$1 name want got
    want=$((BIG_BYTES_MB * 1024 * 1024))
    xfer_script_cancel ctrl-c > "$OUT/dreh-cancel-copy.txt"
    xfer_script_cancel ctrl-x > "$OUT/dreh-cancel-move.txt"
    XFER_EXTRA_FN=xfer_extra_big xfer_guest "$ROOT" cancel_copy "$OUT/dreh-cancel-copy.txt" "$rebuild"
    XFER_EXTRA_FN=xfer_extra_big xfer_guest "$ROOT" cancel_move "$OUT/dreh-cancel-move.txt" 0
    for name in cancel_copy cancel_move; do
        if grep -aq 'explorer: xfer act slot=[0-9]* key=540 st=[45]' "$OUT/$name/serial.txt" 2>/dev/null; then
            ok "$name: the Cancel button was pressed (job went to cancelling)"
        else
            bad "$name: no 'xfer act ... key=540 st=4' line"
            grep -a 'explorer: xfer' "$OUT/$name/serial.txt" 2>/dev/null | tail -n 6
        fi
        got=$(xfer_disk_size "$name" /xfersrc/pack/big.bin)
        if [ "$got" = "$want" ]; then ok "$name: the source file is intact"; else bad "$name: source big.bin is '$got', want $want"; fi
        xfer_disk_has "$name" '^/xfersrc/pack/f[1-6]\.bin' "the six small source files are intact" 6
    done
    got=$(xfer_disk_size cancel_copy /xferdst/pack/big.bin)
    if [ "${got:-0}" -lt "$want" ]; then ok "cancel_copy: no complete copy at the destination (${got:-absent})"; else bad "cancel_copy: the job ran to the end ($got octets)"; fi
    got=$(xfer_disk_size cancel_move /xferdst/pack/big.bin)
    if [ "${got:-0}" -lt "$want" ]; then ok "cancel_move: no complete copy at the destination (${got:-absent})"; else bad "cancel_move: the job ran to the end ($got octets)"; fi
}
