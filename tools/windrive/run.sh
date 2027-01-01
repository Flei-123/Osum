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

. tools/windrive/images.sh
. tools/windrive/guest.sh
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

echo "== 1. the disk"
bash tools/windrive/mkdisk.sh "$W"
rc=$?
[ $rc = 2 ] && { echo "WINDRIVE: skipped"; exit 0; }
[ $rc = 0 ] || { bad "disk fixture"; finish; }

echo "== 2. lib/bitlocker against images made by Windows"
is "test images have the expected checksum" "$(sha256sum "$W/images.tar.xz" | cut -d' ' -f1)" "$IMAGES_SHA"
I="$W/bitlk/bitlk-images"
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

RP=$(field aes-xts-128 RP)

echo "== 3. kernel and programs"
build_guest || { bad "guest build"; finish; }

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

# The shape of the Surface: everything on NVMe, the system in the last partition (so that the Windows partitions lie
# beyond the size of the system volume). Never pass "nvme" to wintest: as a boot word it formats the disk.
surface="$W/surface.img"
cp --sparse=always "$W/disk.img" "$surface"
dd if=/dev/zero of="$surface" bs=1M count=0 seek=400 status=none
echo 'size=16MiB, type=0FC63DAF-8483-4772-8E79-3D69D8477DE4' | sfdisk -q --append "$surface" >/dev/null 2>&1
root_at=$(sfdisk -d "$surface" 2>/dev/null | sed -n 's/.*img6 : start= *\([0-9]*\).*/\1/p')
dd if="$W/root.img" of="$surface" bs=512 seek="${root_at:?no system partition}" conv=notrunc status=none
windows() { dd if="$surface" bs=1M skip=2 count=304 status=none | sha256sum | cut -d' ' -f1; }
untouched=$(windows)
timeout 120 $QEMU_X86 -cpu host -kernel "$W/kernel.mb" -m 1024 -append "osum nokbd nowlock vfs script=wintest surface $RP" \
    -serial "file:$W/nvme.txt" -display none -no-reboot -device isa-debug-exit,iobase=0xf4,iosize=0x04 \
    -drive "file=$surface,format=raw,if=none,id=nv" -device nvme,drive=nv,serial=windrive >/dev/null 2>&1
is "NVMe: both Windows drives are listed" "$(grep -a -cE '^/dev/nvme0p[34]'$'\t' "$W/nvme.txt")" 2
is "NVMe: winvol opens partition 3" "$(value "$W/nvme.txt" nvme-open)" 0
[ "$(value "$W/nvme.txt" nvme-walk)" -gt 10 ] 2>/dev/null && ok "NVMe: the drive can be walked" || bad "NVMe: walk"
is "NVMe: the BitLocker drive behind it opens" "$(value "$W/nvme.txt" nvme-locked)" 0
is "NVMe: a file behind BitLocker" "$(value "$W/nvme.txt" 'sha data.bin')" "$(sha256sum "$W/exp-locked/data.bin" | cut -d' ' -f1)"
is "NVMe: the Windows partitions are unchanged" "$(windows)" "$untouched"
rm -f "$surface"

echo "== 5. damaged volumes, and the Explorer"
bash tools/windrive/fuzz.sh "$W" && ok "damaged volumes never take the kernel down" || bad "fuzz"
bash tools/windrive/ui.sh "$W" && ok "the Explorer shows and opens the drives" || bad "explorer"

echo "== 6. negative control: the checksum notices a write"
boot control "$W/disk.img" control
is "write to the unmounted partition goes through" "$(value "$W/control.txt" control-write)" 512
[ "$(sha256sum "$W/disk.img" | cut -d' ' -f1)" != "$before" ] && ok "and the checksum differs" || bad "checksum blind"
finish
