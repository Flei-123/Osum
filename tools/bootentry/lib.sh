# SPDX-License-Identifier: GPL-2.0-only
# Helpers for tools/bootentry/run.sh: tiny GPT disks with one ESP and a QEMU/OVMF runner.
BE_PART_OFF=$((2048 * 512))
BE_PART_MB=40
BE_CODE=/usr/share/OVMF/OVMF_CODE_4M.fd
BE_VARS=/usr/share/OVMF/OVMF_VARS_4M.fd
BE_KVM=(); [ -w /dev/kvm ] && BE_KVM=(-accel kvm -cpu host)

be_build_fakes() {
    local dir=$1 src=tools/bootentry
    as --32 -o "$dir/fakekernel.o" "$src/fakekernel.s" &&
        ld -m elf_i386 -Ttext=0x1000000 -e _start -o "$dir/osum.mb" "$dir/fakekernel.o" &&
        as --64 -o "$dir/fakewin.o" "$src/fakewin.s" &&
        ld -m i386pep --subsystem 10 -e efi_main --image-base 0x10000000 -s -o "$dir/bootmgfw.efi" "$dir/fakewin.o"
}

# be_disk <img>: GPT disk with one FAT partition typed as ESP, mtools target is "$img@@$BE_PART_OFF".
be_disk() {
    local img=$1
    dd if=/dev/zero of="$img" bs=1M count=0 seek=$((BE_PART_MB + 2)) status=none
    sgdisk -n 1:2048:+${BE_PART_MB}M -t 1:ef00 "$img" > /dev/null 2>&1
    mformat -i "$img@@$BE_PART_OFF" -T $((BE_PART_MB * 2048)) -h 64 -s 32 -F ::
}

# be_orientos_esp <img> <osboot.efi>: the layout the dual-boot installer writes.
be_orientos_esp() {
    local img=$1 efi=$2 dir
    dir=$(dirname "$img")
    be_disk "$img"
    mmd -i "$img@@$BE_PART_OFF" ::EFI ::EFI/BOOT ::EFI/osum
    mcopy -i "$img@@$BE_PART_OFF" "$efi" ::EFI/BOOT/BOOTX64.EFI
    mcopy -i "$img@@$BE_PART_OFF" "$efi" ::EFI/osum/BOOTX64.EFI
    mcopy -i "$img@@$BE_PART_OFF" "$dir/osum.mb" ::EFI/osum/osum.mb
    printf 'keywait 0\nentry OrientOS\nkernel /EFI/osum/osum.mb\ncmdline bootentrygate\n' > "$dir/osboot.cfg"
    mcopy -i "$img@@$BE_PART_OFF" "$dir/osboot.cfg" ::osboot.cfg
}

# be_stick_esp <img> <osboot.efi>: live stick layout (kernel at the root), menu shown so the
# "installed" entry can be picked; default entry 1 boots the stick itself.
be_stick_esp() {
    local img=$1 efi=$2 dir
    dir=$(dirname "$img")
    be_disk "$img"
    mmd -i "$img@@$BE_PART_OFF" ::EFI ::EFI/BOOT
    mcopy -i "$img@@$BE_PART_OFF" "$efi" ::EFI/BOOT/BOOTX64.EFI
    mcopy -i "$img@@$BE_PART_OFF" "$dir/osum.mb" ::osum.mb
    printf 'timeout 3\nmenu shown\nkeywait 0\nentry Live\nkernel /osum.mb\ncmdline livestick\n' > "$dir/stick.cfg"
    mcopy -i "$img@@$BE_PART_OFF" "$dir/stick.cfg" ::osboot.cfg
}

be_add_windows() {
    local img=$1 dir
    dir=$(dirname "$img")
    mmd -i "$img@@$BE_PART_OFF" ::EFI 2> /dev/null
    mmd -i "$img@@$BE_PART_OFF" ::EFI/Microsoft ::EFI/Microsoft/Boot
    mcopy -i "$img@@$BE_PART_OFF" "$dir/bootmgfw.efi" ::EFI/Microsoft/Boot/bootmgfw.efi
}

# be_start <dir> <name> <vars> <esp-bus nvme|usb> [extra NVMe disk image]
be_start() {
    local dir=$1 name=$2 vars=$3 bus=$4 extra=${5:-} dev
    dev="-device nvme,drive=esp,serial=beesp"
    # bootindex keeps the stick first even after osboot put "OrientOS" in front of BootOrder,
    # like a user picking the stick in the firmware boot menu. OVMF then rebuilds BootOrder from
    # the bootindex list and deletes options on unlisted disks, so the extra disk is listed too.
    local idx=""
    [ "$bus" = usb ] && dev="-device qemu-xhci -device usb-storage,drive=esp,bootindex=0" && idx=",bootindex=1"
    [ -n "$extra" ] && dev="$dev -drive file=$extra,format=raw,if=none,id=win -device nvme,drive=win,serial=bewin$idx"
    rm -f "$dir/$name.txt" "$dir/$name.mon"
    qemu-system-x86_64 "${BE_KVM[@]}" -machine q35 -m 1024 -net none \
        -drive "if=pflash,format=raw,unit=0,readonly=on,file=$BE_CODE" \
        -drive "if=pflash,format=raw,unit=1,file=$vars" \
        -drive "file=$dir/$name.img,format=raw,if=none,id=esp" $dev \
        -serial "file:$dir/$name.txt" -monitor "unix:$dir/$name.mon,server,nowait" \
        -display none -no-reboot -pidfile "$dir/$name.pid" &
    local i=0
    while [ ! -S "$dir/$name.mon" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
}

be_wait() {
    local file=$1 want=$2 secs=$3 i=0
    while [ $i -lt $((secs * 5)) ]; do
        grep -aq "$want" "$file" 2> /dev/null && return 0
        sleep 0.2; i=$((i + 1))
    done
    return 1
}

be_key() {
    python3 -I tools/bootloader/hmp.py "$1/$2.mon" "sendkey $3" 0.3
}

be_stop() {
    kill "$(cat "$1/$2.pid" 2> /dev/null)" 2> /dev/null
    wait 2> /dev/null
    rm -f "$1/$2.mon" "$1/$2.pid"
}

be_vars() {
    python3 -I tools/bootentry/ovmfvars.py "$1"
}

be_count_orientos() {
    be_vars "$1" | grep -c "desc=OrientOS "
}

be_first_is_orientos() {
    local first
    first=$(be_vars "$1" | sed -n 's/^BootOrder \([0-9A-F]*\).*/\1/p')
    [ -n "$first" ] && be_vars "$1" | grep -q "^Boot$first desc=OrientOS "
}
