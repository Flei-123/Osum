#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/windrive/guest.sh -- sourced by run.sh and fuzz.sh: the guest (kernel, winvol, wintest, root disk) and one
# boot of it. Needs $W (work directory) and tools/lib/qemu.sh.

build_guest() {
    bash tools/build-kernel.sh "$W/kernel.mb" > "$W/kernel.log" 2>&1 || { tail -20 "$W/kernel.log"; return 1; }
    as --64 -o "$W/crt.o" kernel/user/crt.s
    PROGS="sh winvol wintest"
    ARGS=()
    for p in $PROGS; do
        "$FIRNC" -c "kernel/user/$p.fi" -o "$W/$p.o" > "$W/$p.err" 2>&1 \
            && ld -T kernel/user/user.ld --defsym=USER_ENTRY=_F0.u_start -o "$W/$p.elf" "$W/crt.o" "$W/$p.o" \
            || { echo "$p does not build"; head -20 "$W/$p.err"; return 1; }
        strip --strip-all "$W/$p.elf"
    done
    hash() {
        python3 -I -c 'import hashlib,sys;s=bytes(range(16));print("$osum1$1000$%s$%s" % (s.hex(), hashlib.pbkdf2_hmac("sha256",sys.argv[1].encode(),s,1000).hex()))' "$1"
    }
printf 'root:x:0:0:root:/:/bin/sh\nowner:x:1000:1000:owner:/:/bin/sh\nguest:x:1001:1001:guest:/:/bin/sh\n' > "$W/passwd"
printf 'root:%s\nowner:%s\nguest:%s\n' "$(hash root-pass)" "$(hash owner-pass)" "$(hash guest-pass)" > "$W/shadow"
    bash tools/mkfsfi/mkfs.sh build "$W/root.img" 8192 /bin/ /proc/ /dev/ /etc/ /mnt/ /mnt0/ /medien/ \
        /bin/sh="$W/sh.elf" /bin/winvol="$W/winvol.elf@4755" /bin/wintest="$W/wintest.elf" \
        /etc/passwd="$W/passwd" /etc/shadow="$W/shadow" > "$W/mkfs.log" 2>&1 \
        || { tail -5 "$W/mkfs.log"; return 1; }
}

# boot <name> <disk> <wintest arguments>: serial output lands in $W/<name>.txt
boot() { # name disk words
    cp --sparse=always "$W/root.img" "$W/live-root.img"
    timeout "${BOOT_SECONDS:-600}" $QEMU_X86 -cpu host -kernel "$W/kernel.mb" -m 1024 -append "osum nokbd nowlock vfs script=wintest $3" \
        -serial "file:$W/$1.txt" -display none -no-reboot -device isa-debug-exit,iobase=0xf4,iosize=0x04 \
        -drive "file=$W/live-root.img,format=raw,if=ide,index=0" -drive "file=$2,format=raw,if=ide,index=1" \
        >/dev/null 2>&1
}
