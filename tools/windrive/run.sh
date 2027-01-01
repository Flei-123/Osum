#!/usr/bin/env bash
# tools/windrive/run.sh -- internal Windows drives: NTFS and BitLocker, read only.
#
#   bash tools/windrive/run.sh [workdir]
#
# 1. host: lib/bitlocker against BitLocker images made by Windows (cryptsetup test data).
# 2. guest: a disk laid out like a Windows laptop (EFI, MSR, NTFS, BitLocker, recovery), the kernel, /bin/winvol.
# 3. proof: the disk is bit for bit the same afterwards; negative control: a write to the unmounted partition shows.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/qemu.sh
export FIRNLIB="$ROOT/lib"
. tools/lib/firnenv.sh >/dev/null 2>&1

IMAGES_URL=https://gitlab.com/cryptsetup/cryptsetup/-/raw/main/tests/bitlk-images.tar.xz
IMAGES_SHA=68bf5669f777668112d497234ebe2166b5feaf0e33b206b095b917f82937bd30
MANY=10500
if [ -n "${1:-}" ]; then W=$1; mkdir -p "$W"; else W=$(mktemp -d); trap 'rm -rf "$W"' EXIT; fi

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
is()  { if [ "$2" = "$3" ]; then ok "$1 ($2)"; else bad "$1: got '$2', want '$3'"; fi; }
value() { grep -a -m1 "^wt: $2 = " "$1" | sed 's/.* = //' | tr -d '\r'; }
finish() { echo "WINDRIVE: $pass ok, $fail failed"; [ "$fail" = 0 ]; exit; }

for tool in qemu-system-x86_64 mkntfs ntfsfix sfdisk gcc python3 curl; do
    command -v "$tool" >/dev/null 2>&1 || { echo "WINDRIVE: skipped, $tool missing"; exit 0; }
done
python3 -c 'import cryptography' 2>/dev/null || { echo "WINDRIVE: skipped, python cryptography missing"; exit 0; }

echo "== 1. lib/bitlocker against images made by Windows"
curl -sS -m 60 -o "$W/images.tar.xz" "$IMAGES_URL" || { echo "WINDRIVE: skipped, test images not reachable"; exit 0; }
is "test images have the expected checksum" "$(sha256sum "$W/images.tar.xz" | cut -d' ' -f1)" "$IMAGES_SHA"
mkdir -p "$W/bitlk" && tar -xJf "$W/images.tar.xz" -C "$W/bitlk"
I="$W/bitlk/bitlk-images"
field() { awk -v s="[bitlk-$1]" -v k="$2=" '$0==s{f=1;next} /^\[/{f=0} f&&index($0,k)==1{print substr($0,length(k)+1)}' "$I/images.conf"; }
"$FIRNC" --profile=app tools/windrive/bitlk_oracle.fi -o "$W/oracle" || { bad "oracle does not compile"; finish; }
serial() { od -An -tx8 -j72 -N8 "$1" 2>/dev/null | tr -d ' ' | tr a-f A-F; }
for n in aes-xts-128 aes-xts-256 aes-cbc-128 aes-cbc-256 aes-xts-128-4k aes-cbc-128-4k; do
    "$W/oracle" "$I/bitlk-$n.img" recovery "$(field $n RP)" "$W/plain" >/dev/null
    is "$n: recovery password opens it (NTFS serial)" "$(serial "$W/plain")" "$(field $n UUID)"
    rm -f "$W/plain"
done
"$W/oracle" "$I/bitlk-aes-xts-128.img" password "$(field aes-xts-128 PW)" "$W/plain" >/dev/null
is "user password opens it" "$(serial "$W/plain")" "$(field aes-xts-128 UUID)"
"$W/oracle" "$I/bitlk-aes-xts-128-clearkey-only.img" clear - "$W/plain" >/dev/null
is "clear key needs no secret" "$(dd if="$W/plain" bs=1 skip=3 count=4 status=none)" "NTFS"
rm -f "$W/plain"
"$W/oracle" "$I/bitlk-aes-xts-128.img" password wrong "$W/plain" >/dev/null
is "negative control: a wrong password opens nothing" "$?" 1
"$W/oracle" "$I/bitlk-aes-cbc-elephant-128.img" password "$(field aes-cbc-elephant-128 PW)" "$W/plain" >/dev/null
is "Elephant diffuser is refused, not misread" "$?" 4

echo "== 2. the disk"
gcc -O2 -w tools/windrive/mkvol.c -lntfs-3g -o "$W/mkvol" || { bad "mkvol does not compile"; finish; }
blank() { dd if=/dev/zero of="$1" bs=1M count=0 seek="$2" status=none; }
mkdir -p "$W/exp" "$W/exp-locked"
blank "$W/win.ntfs" 200; mkntfs -q -F -Q -L Windows "$W/win.ntfs" >/dev/null 2>&1
"$W/mkvol" "$W/win.ntfs" "$MANY" "$W/exp" || { bad "cannot fill the NTFS volume"; finish; }
blank "$W/small.ntfs" 32; mkntfs -q -F -Q -L Secret "$W/small.ntfs" >/dev/null 2>&1
"$W/mkvol" "$W/small.ntfs" 0 "$W/exp-locked" || { bad "cannot fill the small volume"; finish; }
real="$I/bitlk-aes-xts-128.img"
RP=$(field aes-xts-128 RP)
eval "$("$W/oracle" "$real" recovery "$RP" -key | grep '^key=')"
python3 -I tools/windrive/mkbitlk.py "$real" "$W/small.ntfs" "$W/locked.img" "$key" "$header_offset" "$header_bytes" \
    || { bad "cannot build the BitLocker volume"; finish; }
blank "$W/disk.img" 320
sfdisk -q "$W/disk.img" >/dev/null <<'PARTS' || { bad "partition table"; finish; }
label: gpt
start=2048, size=512KiB, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B
start=3072, size=512KiB, type=E3C9E316-0B5C-4DB8-817D-F92DF00215AE
start=4096, size=200MiB, type=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7
size=100MiB, type=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7
size=4MiB, type=DE94BBA4-06D1-4D40-A16A-BFD50179D6AC
PARTS
dd if="$W/win.ntfs" of="$W/disk.img" bs=1M seek=2 conv=notrunc status=none
dd if="$W/locked.img" of="$W/disk.img" bs=1M seek=202 conv=notrunc status=none

echo "== 3. kernel and programs"
bash tools/build-kernel.sh "$W/kernel.mb" > "$W/kernel.log" 2>&1 || { bad "kernel build"; tail -20 "$W/kernel.log"; finish; }
as --64 -o "$W/crt.o" kernel/user/crt.s
PROGS="sh winvol wintest"
ARGS=()
for p in $PROGS; do
    "$FIRNC" -c "kernel/user/$p.fi" -o "$W/$p.o" > "$W/$p.err" 2>&1 \
        && ld -T kernel/user/user.ld --defsym=USER_ENTRY=_F0.u_start -o "$W/$p.elf" "$W/crt.o" "$W/$p.o" \
        || { bad "$p does not build"; head -20 "$W/$p.err"; finish; }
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
    || { bad "root disk"; tail -5 "$W/mkfs.log"; finish; }

boot() { # name disk words
    cp --sparse=always "$W/root.img" "$W/live-root.img"
    timeout 600 $QEMU_X86 -cpu host -kernel "$W/kernel.mb" -m 1024 -append "osum nokbd nowlock vfs script=wintest $3" \
        -serial "file:$W/$1.txt" -display none -no-reboot -device isa-debug-exit,iobase=0xf4,iosize=0x04 \
        -drive "file=$W/live-root.img,format=raw,if=ide,index=0" -drive "file=$2,format=raw,if=ide,index=1" \
        >/dev/null 2>&1
}

echo "== 4. in the guest"
before=$(sha256sum "$W/disk.img" | cut -d' ' -f1)
boot run "$W/disk.img" "$RP"
after=$(sha256sum "$W/disk.img" | cut -d' ' -f1)
R="$W/run.txt"
is "the pass ran to its end" "$(value "$R" done)" 1
is "list names NTFS and BitLocker partitions only" "$(grep -a -cE '^/dev/hdb[0-9]'$'\t' "$R")" 2
grep -a -E '^/dev/hdb' "$R" | tr '\t' ' ' | sed 's/^/        /'
is "winvol open" "$(value "$R" open)" 0
is "root directory entries (with . and ..)" "$(value "$R" root-entries)" 14
is "10500 files listed (with . and ..)" "$(value "$R" many-entries)" $((MANY+2))
is "umlaut folder with a 200 character name" "$(value "$R" umlaut-entrys)" 3
want() { sha256sum "$1" | cut -d' ' -f1; }
sha() { value "$R" "sha $1"; }
is "fragmented file" "$(sha frag.bin)" "$(want "$W/exp/frag.bin")"
is "32 MiB file" "$(sha big.bin)" "$(want "$W/exp/big.bin")"
is "compressed file" "$(sha comp/text.txt)" "$(want "$W/exp/text.txt")"
is "lookups through the index, case ignored" "$(value "$R" lookups-ok)" 4
is "a missing name is not found" "$(value "$R" missing-size)" 0
is "size above 4 GiB" "$(value "$R" huge-size)" $((5*1024*1024*1024+12))
is "data behind 5 GiB" "$(value "$R" huge-mark)" 1
is "a hole reads as 4096 zeros" "$(value "$R" huge-hole)" 4096
is "cloud placeholder is an error (ENODATA)" "$(value "$R" cloud-errno)" 61
is "WOF file is an error (EOPNOTSUPP)" "$(value "$R" wof-errno)" 95
is "a junction is not followed" "$(value "$R" junction-entries)" 2
is "files are for the owner only (0400)" "$(value "$R" hello-mode)" 256
for k in create-errno write-errno unlink-errno; do
    [ "$(value "$R" $k)" != 0 ] && [ -n "$(value "$R" $k)" ] && ok "$k: $(value "$R" $k)" || bad "$k: the write went through"
done
is "raw write to the mounted Windows partition" "$(value "$R" raw-write-win)" 0
is "unmount" "$(value "$R" after-um)" 0
is "wrong recovery password" "$(value "$R" wrong-secret)" 3
is "right recovery password" "$(value "$R" right-secret)" 0
is "file behind BitLocker" "$(sha data.bin)" "$(want "$W/exp-locked/data.bin")"
is "raw write to the unlocked partition" "$(value "$R" raw-write-locked)" 0
is "user account, wrong password" "$(value "$R" wrong-password)" 2
is "user account, mount system call" "$(value "$R" user-mount)" 1
is "user account, raw device" "$(value "$R" user-raw)" 13
is "user account, right password" "$(value "$R" right-password)" 0
is "the owner reads the file (1000 + bytes)" "$(value "$R" owner-reads)" 1014
is "another account reads" "$(value "$R" stranger-reads)" 13
is "another account lists" "$(value "$R" stranger-lists)" 13
is "the whole disk is unchanged" "$after" "$before"
bytes=$(value "$R" read-bytes); ms=$(value "$R" read-kib-ms)
echo "        measured: 32 MiB read in ${ms:-?} ms, 10500 entries listed in $(value "$R" many-ms) ms," \
    "BitLocker unlock $(value "$R" unlock-ms) ms"

echo "== 5. negative control: the checksum notices a write"
boot control "$W/disk.img" control
is "write to the unmounted partition goes through" "$(value "$W/control.txt" control-write)" 512
[ "$(sha256sum "$W/disk.img" | cut -d' ' -f1)" != "$before" ] && ok "and the checksum differs" || bad "checksum blind"
finish
