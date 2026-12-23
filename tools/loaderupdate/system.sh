# SPDX-License-Identifier: GPL-2.0-only
# Installed-system harness: the disk boots over OVMF from its own ESP, `ota` runs in the guest.

ESP_OFF=1048576
ZIEL="$D/sys/ziel.img"

esp_sha() { mcopy -i "$ZIEL@@$ESP_OFF" "::/$1" - 2>/dev/null | sha256sum | cut -d' ' -f1; }
esp_put() { mcopy -o -i "$ZIEL@@$ESP_OFF" "$1" "::/$2"; }
esp_has() { mdir -i "$ZIEL@@$ESP_OFF" "::/$1" > /dev/null 2>&1; }
sha() { sha256sum "$1" | cut -d' ' -f1; }

lu_build_old_ota() {
    local f="$D/old"
    as --64 -o "$D/crt.o" kernel/user/crt.s &&
        (cd "$f" && FIRNLIB="$f/lib" "$FIRNC" kernel/user/ota.fi -o "$D/ota-old.o") > "$D/ota-old.log" 2>&1 &&
        ld -T kernel/user/user.ld --defsym=USER_ENTRY=_F0.u_start -o "$D/ota-old" "$D/crt.o" "$D/ota-old.o" &&
        strip --strip-all "$D/ota-old"
}

lu_install() {
    mkdir -p "$D/sys"
    printf 'timeout 0\n' > "$D/stand.cfg"
    printf 'logo\n' > "$D/stand.logo"
    printf 'source=https://10.0.2.2:1\nname=gate\nchannel=dev\nabstand=3600\nauto=nein\n' > "$D/ota.conf"
    local share=/usr/share/osboot
    OTA_CONF="$D/ota.conf" ZIEL_MIB=96 \
        EXTRA="/usr/ /usr/share/ $share/ $share/osboot.efi=$D/next.efi $share/osboot.cfg=$D/stand.cfg $share/osboot.logo=$D/stand.logo $share/broken.efi=$D/broken.efi /bin/ota-old=$D/ota-old" \
        bash tools/install/build.sh "$D/sys" > "$D/build.log" 2>&1 || { tail -20 "$D/build.log"; return 1; }
    head -c $((96 * 1024 * 1024)) /dev/zero > "$ZIEL"
    OTA_DRIVE=ahci OUT="$D/sys" bash tools/install/oneshot.sh inst iso "install /dev/sda --yes;exit" 900 > /dev/null 2>&1
    [ "$(cat "$D/sys/inst.rc" 2>/dev/null)" = 21 ] || { tail -20 "$D/sys/inst.txt"; return 1; }
    mmd -i "$ZIEL@@$ESP_OFF" "::EFI/$BRAND_SLUG" 2>/dev/null
    esp_put "$D/stand.logo" osboot.logo
    lu_put_loaders "$D/installed.efi"
    cp --sparse=always "$ZIEL" "$D/base.img"
}

lu_put_loaders() { esp_put "$1" EFI/BOOT/BOOTX64.EFI && esp_put "$1" "EFI/$BRAND_SLUG/BOOTX64.EFI"; }

lu_fresh() { cp --sparse=always "$D/base.img" "$ZIEL"; }

lu_set_script() {
    printf 'timeout 0\nkeywait 0\nentry Gate\nkernel /osum.mb\ncmdline osum vfs nokbd nosched noproc nofs noring3 initsh script=%s\n' "$1" > "$D/sys/run.cfg"
    esp_put "$D/sys/run.cfg" osboot.cfg
}

# One boot of the disk; serial output in $D/sys/<name>.txt
lu_run() { # name script [limit]
    lu_set_script "$2"
    ESP_KEEP=1 OTA_DRIVE=ahci OUT="$D/sys" bash tools/install/oneshot.sh "$1" platte "" "${3:-300}" > /dev/null 2>&1
    sed -i -e 's/\x1b\[[0-9;=]*[a-zA-Z]//g' "$D/sys/$1.txt" 2>/dev/null
}

out_has() { grep -aqF -- "$2" "$D/sys/$1.txt" && ok "$3" || bad "$3 -- '$2' missing"; }
out_hasnot() { grep -aqF -- "$2" "$D/sys/$1.txt" && bad "$3 -- '$2' present" || ok "$3"; }

lu_loaders_are() { # expected-file text
    gleich "$2: EFI/BOOT" "$(esp_sha EFI/BOOT/BOOTX64.EFI)" "$(sha "$1")"
    gleich "$2: EFI/$BRAND_SLUG" "$(esp_sha "EFI/$BRAND_SLUG/BOOTX64.EFI")" "$(sha "$1")"
}

lu_system_cases() {
    echo "== 3. installed system: stage, probation boot, confirm =="
    lu_fresh
    lu_run stage "ota system loader osboot;ota system loader status;exit"
    out_has stage "loader: new osboot staged, the next restart tries it" "update stages instead of replacing"
    out_has stage "loader: new osboot on probation, starts so far: 0" "status shows the probation"
    lu_loaders_are "$D/installed.efi" "installed loader untouched while staged"
    gleich "candidate on the ESP is the shipped loader" "$(esp_sha loader.nxt)" "$(sha "$D/next.efi")"
    cp --sparse=always "$ZIEL" "$D/staged.img"

    lu_run unhealthy "ota set healthy 2;ota set frist 3;ota boot nirgends;cat /var/log/ota.log;exit"
    out_has unhealthy "osboot: trying new loader 1" "probation boot goes through the candidate"
    out_has unhealthy "new loader not confirmed" "unhealthy start: not taken over"
    lu_loaders_are "$D/installed.efi" "unhealthy start keeps the installed loader"

    lu_run confirm "ota set healthy 2;ota boot sh;ota system loader status;exit"
    out_has confirm "osboot: trying new loader 2" "second probation start"
    out_has confirm "loader: osboot updated" "healthy boot takes the new loader over"
    lu_loaders_are "$D/next.efi" "after the confirm"
    gleich "previous loader kept" "$(esp_sha EFI/BOOT/PREVIOUS.EFI)" "$(sha "$D/installed.efi")"
    esp_has loader.nxt || esp_has loader.try && bad "probation files left behind" || ok "probation files removed"

    lu_run after "ota system loader status;exit"
    out_hasnot after "trying new loader" "after the confirm the loader boots directly"
    out_has after "loader: osboot active" "status: active"

    echo "-- broken new loader"
    lu_run brk "cp /usr/share/osboot/broken.efi /usr/share/osboot/osboot.efi;ota system loader osboot;exit"
    lu_run brkboot "ota confirm;ota system loader status;echo LU-BOOTED;exit"
    out_has brkboot "new loader failed, keeping the installed" "broken loader: rejected by the installed one"
    out_has brkboot "LU-BOOTED" "broken loader: system boots"
    lu_loaders_are "$D/next.efi" "broken loader never taken over"

    echo "-- osboot.logo lost: the migration path must not overwrite a capable loader"
    lu_fresh
    mdel -i "$ZIEL@@$ESP_OFF" ::osboot.logo
    lu_run nologo "ota system loader osboot;echo LU-DONE;exit"
    out_has nologo "loader: osboot installed" "missing pieces completed"
    lu_loaders_are "$D/installed.efi" "capable loader untouched without logo"

    echo "-- installed loader without probation support"
    lu_fresh
    lu_put_loaders "$D/legacy.efi"
    lu_run legacy "ota system loader osboot;echo LU-DONE;exit"
    out_has legacy "replaced without automatic fallback" "by hand: replaced, and it says there is no fallback"
    lu_loaders_are "$D/next.efi" "legacy replaced by hand"
    gleich "legacy loader kept as PREVIOUS.EFI" "$(esp_sha "EFI/$BRAND_SLUG/PREVIOUS.EFI")" "$(sha "$D/legacy.efi")"
}
