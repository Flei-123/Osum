# SPDX-License-Identifier: GPL-2.0-only
# Records every disk write of a loader update and boots what a power cut at each one leaves.

lu_record() { # name script
    lu_set_script "$2"
    cp --sparse=always "$ZIEL" "$D/$1.before"
    ESP_KEEP=1 DISK_WRITE_LOG="$D/$1.writes" OTA_DRIVE=ahci OUT="$D/sys" \
        bash tools/install/oneshot.sh "$1" platte "" 600 > /dev/null 2>&1
}

lu_replay() { # name label=file...
    local name=$1
    shift
    python3 -I tools/loaderupdate/replay.py "$D/$name.before" "$D/$name.writes" "$D/$name.states" "$@" \
        EFI/BOOT/BOOTX64.EFI "EFI/$BRAND_SLUG/BOOTX64.EFI" > "$D/$name.replay"
}

lu_boot_state() { # image name
    cp --sparse=always "$1" "$ZIEL"
    lu_run "$2" "echo LU-BOOTED;exit" 120
    grep -aq "^LU-BOOTED" "$D/sys/$2.txt"
}

lu_boot_all_states() { # name
    local img n=0 failed=0
    for img in "$D/$1.states"/*.img; do
        n=$((n + 1))
        lu_boot_state "$img" "$1-$n" || { failed=$((failed + 1)); echo "        does not boot: $(basename "$img")"; }
    done
    [ "$n" -gt 0 ] && [ "$failed" = 0 ] && ok "$1: every distinct cut state boots ($n)" || bad "$1: $failed of $n states do not boot"
}

lu_cut_case() { # name script label=file...
    local name=$1 script=$2
    shift 2
    lu_record "$name" "$script"
    if lu_replay "$name" "$@"; then ok "$name: no cut leaves a loader missing or half written ($(tail -1 "$D/$name.replay"))"
    else bad "$name: $(tail -1 "$D/$name.replay")"; grep -a VIOLATION "$D/$name.replay" | head -5; fi
    cp "$D/$name.replay" "$D/sys/$name.replay"
    local after="$D/$name.after"
    cp --sparse=always "$ZIEL" "$after"
    lu_boot_all_states "$name"
    rm -rf "$D/$name.states"
    cp --sparse=always "$after" "$ZIEL"
}

lu_powercut_cases() {
    echo "== 4. power cut at every write of the update =="
    lu_fresh
    lu_cut_case cut-stage "ota system loader osboot;exit" "old=$D/installed.efi" "new=$D/next.efi"
    lu_cut_case cut-confirm "ota confirm;echo LU-CONFIRM;exit" "old=$D/installed.efi" "new=$D/next.efi"
    lu_loaders_are "$D/next.efi" "recorded confirm took the loader over"
    lu_fresh
    lu_put_loaders "$D/legacy.efi"
    lu_cut_case cut-manual "ota system loader osboot;exit" "old=$D/legacy.efi" "new=$D/next.efi"
}

lu_counter_proofs() {
    echo "== 5. counter-proof: the old ota (remove + rename) =="
    lu_fresh
    lu_put_loaders "$D/legacy.efi"
    lu_record cut-old "ota-old system loader osboot;exit"
    lu_replay cut-old "old=$D/legacy.efi" "new=$D/next.efi" && bad "old way: no violation found" \
        || ok "old way: cuts that leave no complete loader ($(tail -1 "$D/cut-old.replay"))"
    local img
    img=$(ls "$D/cut-old.states"/bad*.img 2>/dev/null | head -1)
    if [ -n "$img" ] && ! lu_boot_state "$img" old-cut; then ok "old way: such a disk does not boot"
    else bad "old way: the violating state still boots"; fi
    lu_fresh
    lu_run oldbrk "cp /usr/share/osboot/broken.efi /usr/share/osboot/osboot.efi;ota-old system loader osboot;exit"
    lu_run oldbrkboot "echo LU-BOOTED;exit" 120
    grep -aq "^LU-BOOTED" "$D/sys/oldbrkboot.txt" && bad "old way + broken loader still boots" \
        || ok "old way + broken loader: the machine no longer boots"
}
