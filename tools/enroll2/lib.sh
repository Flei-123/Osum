# SPDX-License-Identifier: GPL-2.0-only
# Helpers of the enroll2 gate: test bridge server, image build, VM start, book queries.
# Expects the caller to set OUT (scratch dir), QEMU_X86, KVM, OSB_CODE and OSB_VARS.

E2_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
E2_SRV_HOST_IP=10.0.2.2
E2_NAME_RE='^LIVE-Gate-Stick-[0-9a-f]{4}$'
E2_PIDS=()

e2_ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
e2_bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

e2_wait_line() {
    local file=$1 pattern=$2 limit=$3 t=0
    while [ "$t" -lt "$limit" ]; do
        grep -qaE "$pattern" "$file" 2>/dev/null && return 0
        sleep 1; t=$((t + 1))
    done
    return 1
}

e2_stop_vms() {
    local p
    for p in "${E2_PIDS[@]}"; do kill "$p" 2>/dev/null; wait "$p" 2>/dev/null; done
    E2_PIDS=()
}

e2_book() { python3 -I "$E2_DIR/book.py" "$E2_SRV" "$1"; }

# e2_wait_hosts <awk regex on hostname> <count> <seconds>
e2_wait_hosts() {
    local re=$1 want=$2 limit=$3 t=0
    while [ "$t" -lt "$limit" ]; do
        [ "$(e2_book list | awk -F'\t' -v re="$re" '$2 ~ re' | wc -l)" -ge "$want" ] && return 0
        sleep 2; t=$((t + 2))
    done
    return 1
}

e2_ids_of() { e2_book list | awk -F'\t' -v re="$1" '$2 ~ re {print $1}' | sort; }

e2_start_bridge() {
    E2_SRV=$OUT/srv; mkdir -p "$E2_SRV"
    local http_port=$((18700 + $$ % 100)) tls_port=$((18900 + $$ % 100))
    E2_TLS_PORT=$tls_port
    python3 -I "$E2_DIR/../hwnet/mkcerts.py" "$OUT/certs" jarvis.test > "$OUT/certs.log" 2>&1 || return 1
    python3 -I -c 'import sys; sys.path.insert(0, sys.argv[1]); import enroll; print(enroll.create(sys.argv[2], "gate-uid", "enroll2 gate"))' \
        "$E2_DIR/../bridge-server" "$E2_SRV" > "$OUT/enroll.token" || return 1
    python3 "$E2_DIR/../bridge-server/bridge_server.py" --port "$http_port" --bind 127.0.0.1 --root "$E2_SRV" > "$OUT/server.log" 2>&1 &
    E2_SERVER_PIDS=($!)
    python3 "$E2_DIR/../stab/tlsfront.py" --cert "$OUT/certs/good.pem" --key "$OUT/certs/good.key" --port "$tls_port" \
        --upstream "$http_port" --log "$OUT/front.log" > "$OUT/port.log" 2>&1 &
    E2_SERVER_PIDS+=($!)
    local i
    for i in $(seq 1 40); do
        curl -s --max-time 2 "http://127.0.0.1:$http_port/bridge/health" 2>/dev/null | grep -q . && return 0
        sleep 0.25
    done
    return 1
}

e2_stop_bridge() {
    local p
    for p in "${E2_SERVER_PIDS[@]:-}"; do [ -n "$p" ] && kill "$p" 2>/dev/null; done
}

e2_make_conf() {
    {
        printf 'server = %s:%s\n' "$E2_SRV_HOST_IP" "$E2_TLS_PORT"
        sed 's/^servername[[:space:]]*=.*/servername = jarvis.test/' "$E2_DIR/../../assets/jarvis/permissions-hp.conf"
    } > "$OUT/permissions.conf"
}

# e2_build <outdir> [VAR=value ...]
e2_build() {
    local dir=$1; shift
    env BOOT_KERNEL_COPY=1 IMAGE_PROFILE=universal JARVIS_CONF="$OUT/permissions.conf" OTA_ROOTS="$OUT/certs/ca.pem" \
        JARVIS_ENROLL_TOKEN="$OUT/enroll.token" "$@" bash tools/usbimg/build.sh "$dir" > "$dir.log" 2>&1
}

e2_smbios() { # <serial>
    printf 'type=1,manufacturer=Gate,product=Stick,serial=%s,uuid=0a1b2c3d-0000-4000-8000-%012d' \
        "$1" "$(printf '%s' "$1" | cksum | cut -d' ' -f1)"
}

# e2_live_boot <stick image> <tag> <serial> <mac>
e2_live_boot() {
    local img=$1 tag=$2 serial=$3 mac=$4
    cp "$img" "$OUT/live-$tag.img"
    $QEMU_X86 "${KVM[@]}" -smp 2 -m 1024 -smbios "$(e2_smbios "$serial")" \
        -drive "if=none,id=stick,file=$OUT/live-$tag.img,format=raw" -device ide-hd,drive=stick,bus=ide.0,bootindex=0 \
        -netdev user,id=n0 -device "e1000,netdev=n0,mac=$mac" -serial "file:$OUT/live-$tag.txt" -display none -no-reboot > /dev/null 2>&1 &
    E2_PIDS+=($!)
}

# e2_disk_boot <disk image> <tag> <serial> <mac>
e2_disk_boot() {
    local img=$1 tag=$2 serial=$3 mac=$4
    cp "$OSB_VARS" "$OUT/vars-$tag.fd"
    $QEMU_X86 "${KVM[@]}" -machine q35 -smp 2 -m 1024 -smbios "$(e2_smbios "$serial")" \
        -drive "if=pflash,format=raw,readonly=on,file=$OSB_CODE" -drive "if=pflash,format=raw,file=$OUT/vars-$tag.fd" \
        -drive "if=none,id=d0,file=$img,format=raw" -device ide-hd,drive=d0,bus=ide.0,bootindex=0 \
        -netdev user,id=n0 -device "e1000,netdev=n0,mac=$mac" -serial "file:$OUT/disk-$tag.txt" -display none -no-reboot > /dev/null 2>&1 &
    E2_PIDS+=($!)
}

# e2_install <bau dir> <disk image> <serial log> <typed name>
e2_install() {
    local bau=$1 img=$2 ser=$3 name=$4
    timeout 2400 $QEMU_X86 -m 512 -kernel "$bau/osum.mb" -initrd "$bau/root.img" \
        -append "modfs osum vfs gfx wm wig wmhold wmdauer wighalt=1800 nokbd nosched noproc nofs lang=en uiscale=1 wigapp=/bin/installer,now,beside,account=gate,password=gatepw1,devname=$name" \
        -serial "file:$ser" -display none -no-reboot -device VGA,edid=on,xres=1280,yres=800,vgamem_mb=32 \
        -drive "file=$img,format=raw,if=ide,index=0" > /dev/null 2>&1 &
    local qp=$!
    e2_wait_line "$ser" 'installer: done|installer: ERROR|installer: BESIDE_NO' 2300
    sleep 3; kill "$qp" 2>/dev/null; wait "$qp" 2>/dev/null
    grep -qa 'installer: done' "$ser"
}

# e2_installed_mkfs <disk image> <mkfs.sh op> [args...]: runs mkfs.sh on the installed Osum root partition
e2_installed_mkfs() {
    local img=$1 p start end listing part=$OUT/root.part
    shift
    for p in 3 4 5 6; do
        start=$(sgdisk -i "$p" "$img" 2>/dev/null | awk '/First sector/ {print $3}')
        end=$(sgdisk -i "$p" "$img" 2>/dev/null | awk '/Last sector/ {print $3}')
        [ -n "$start" ] || continue
        dd if="$img" of="$part" bs=512 skip="$start" count=$((end - start + 1)) status=none 2>/dev/null
        listing=$(bash tools/mkfsfi/mkfs.sh list "$part" 2>/dev/null)
        if grep -q '^/etc/hostname ' <<< "$listing"; then
            local op=$1; shift
            bash tools/mkfsfi/mkfs.sh "$op" "$part" "$@" 2>/dev/null
            local rc=$?
            rm -f "$part"
            return $rc
        fi
    done
    rm -f "$part"
    return 1
}

# e2_installed_has <disk image> <path>: 0 = present, 1 = absent, 2 = root partition not readable
e2_installed_has() {
    local listing
    listing=$(e2_installed_mkfs "$1" list) && [ -n "$listing" ] || return 2
    grep -q "^$2 " <<< "$listing"
}
