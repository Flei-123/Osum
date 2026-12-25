#!/usr/bin/env bash
#
# Usage:  bash tools/install/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/pidkill.sh
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
OUT=${OUT:-/tmp/install-run}
mkdir -p "$OUT"
export OUT

pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
equals() { if [ "$2" = "$3" ]; then ok "$1: $2"; else bad "$1: '$2', expected '$3'"; fi; }
num() {
    local name=$1 value=$2 op=$3 want=$4
    if [ -z "$value" ]; then bad "$name: not a number (expected $op $want)"; return; fi
    if [ "$value" -"$op" "$want" ] 2>/dev/null; then ok "$name: $value"
    else bad "$name: $value, expected $op $want"; fi
}
has() { grep -qaF "$2" "$1" && ok "$3" || bad "$3 -- '$2' is missing"; }
lacks() { grep -qaF "$2" "$1" && bad "$3 -- '$2' is there and should not be" || ok "$3"; }

boot() { # name medium script [limit]
    OUT="$OUT" bash tools/install/oneshot.sh "$1" "$2" "${3:-}" "${4:-900}" > /dev/null 2>&1
    sed -i -e 's/\x1b\[[0-9;=]*[a-zA-Z]//g' "$OUT/$1.txt" 2>/dev/null
    cat "$OUT/$1.rc" 2>/dev/null
}

blank_disk() {
    rm -f "$OUT/ziel.img"
    head -c $((${ZIEL_MIB:-256} * 1024 * 1024)) /dev/zero > "$OUT/ziel.img"
}

echo "== 1. the map, and the format that must NOT have changed =="

map=$(python3 tools/kernel/memmap.py kernel 2>&1 | tail -1)
echo "        $map"
case "$map" in *"0 collisions"*) ok "kdata without collision" ;; *) bad "kdata: $map" ;; esac

mkdir -p "$OUT/fmt"
echo "hello" > "$OUT/fmt/a.txt"
git show main:tools/osum/mkfs.py > "$OUT/fmt/mkfs-main.py" 2>/dev/null
if [ -s "$OUT/fmt/mkfs-main.py" ]; then
    PYTHONPATH="$ROOT/tools/brand" python3 "$OUT/fmt/mkfs-main.py" build "$OUT/fmt/old.img" 4096 /x/ \
        "/x/a=$OUT/fmt/a.txt" > /dev/null 2>&1
    bash tools/mkfsfi/mkfs.sh build "$OUT/fmt/new.img" 4096 /x/ \
        "/x/a=$OUT/fmt/a.txt" > /dev/null 2>&1
    if cmp -s "$OUT/fmt/old.img" "$OUT/fmt/new.img"; then
        ok "an image without --maps is octet for octet that of main ($(stat -c%s "$OUT/fmt/new.img") bytes)"
    else
        bad "the image changed -- the block map is not an extension but a new format"
    fi
else
    bad "mkfs.py from main not readable (no git tree?)"
fi
bash tools/mkfsfi/mkfs.sh build "$OUT/fmt/big.img" 4096 --karten=8 /x/ \
    "/x/a=$OUT/fmt/a.txt" > /dev/null 2>&1
if cmp -s "$OUT/fmt/new.img" "$OUT/fmt/big.img"; then
    bad "--maps=8 changes nothing -- the reserve is not created"
else
    ok "--maps=8 creates a different tree (table moves)"
fi
geometry=$(python3 - "$OUT/fmt/big.img" <<'EOF'
import struct, sys
d = open(sys.argv[1], "rb").read(512)
print(struct.unpack_from("<Q", d, 72)[0], struct.unpack_from("<Q", d, 40)[0],
      struct.unpack_from("<Q", d, 48)[0])
EOF
)
equals "superblock with reserve (maps itab data)" "$geometry" "8 9 41"

echo
echo "== 2. the installation, and what the HOST finds on the disk =="

bash tools/install/build.sh "$OUT" > "$OUT/bauen.log" 2>&1 || {
    echo "== build.sh failed"; tail -20 "$OUT/bauen.log"; exit 1; }
grep -aE '^   (kern|programme|quelle|pakete)' "$OUT/bauen.log" | sed 's/^/        /'

blank_disk
cp -f "$OUT/ziel.img" "$OUT/empty.img"
rc=$(boot dryrun iso "install /dev/hda;exit" 600)
equals "dry run: exit code" "$rc" "21"
has "$OUT/dryrun.txt" "install: dry run" "the dry run says it writes nothing"
if cmp -s "$OUT/ziel.img" "$OUT/empty.img"; then
    ok "CONTROL RUN: without --yes the disk is untouched byte for byte"
else
    bad "without --yes something was written"
fi

rc=$(boot inst iso "install /dev/hda --yes;exit" 900)
equals "installation: exit code" "$rc" "21"
has "$OUT/inst.txt" "install: gpt ok" "GPT written"
has "$OUT/inst.txt" "install: fat32 ok" "FAT32 created"
has "$OUT/inst.txt" "install: done" "the installation reports done"
copied=$(grep -aoE 'install: copied=[0-9]+' "$OUT/inst.txt" | sed 's/.*=//')
grown=$(grep -aoE 'install: grown=[0-9]+' "$OUT/inst.txt" | sed 's/.*=//')
num "sectors copied" "$copied" ge 8192
num "root file system grown to" "$grown" ge 400000
sectors=$(grep -aoE 'ata0 sectors=[0-9]+' "$OUT/inst.txt" | head -1 | sed 's/.*=//')
equals "IDENTIFY reports the disk size" "$sectors" "524288"

python3 - "$OUT/ziel.img" > "$OUT/gpt.txt" 2>&1 <<'EOF'
import struct, sys, zlib
f = open(sys.argv[1], "rb")
d = f.read(1024 + 128 * 128)
print("mbr_sig", d[510] == 0x55 and d[511] == 0xAA)
print("mbr_typ", hex(d[446 + 4]))
h = d[512:512 + 92]
print("magic", h[:8].decode())
h0 = bytearray(h); h0[16:20] = b"\0\0\0\0"
print("hdr_crc_ok", struct.unpack_from("<I", h, 16)[0] == zlib.crc32(bytes(h0)))
arr = d[1024:1024 + 128 * 128]
print("arr_crc_ok", struct.unpack_from("<I", h, 88)[0] == zlib.crc32(arr))
print("cur", struct.unpack_from("<Q", h, 24)[0])
print("bak", struct.unpack_from("<Q", h, 32)[0])
f.seek(0, 2); n = f.tell() // 512
f.seek((n - 1) * 512); b = f.read(512)[:92]
b0 = bytearray(b); b0[16:20] = b"\0\0\0\0"
print("bak_magic", b[:8].decode())
print("bak_crc_ok", struct.unpack_from("<I", b, 16)[0] == zlib.crc32(bytes(b0)))
f.seek((n - 33) * 512); barr = f.read(128 * 128)
print("bak_arr_equal", barr == arr)
for i in range(2):
    e = arr[i * 128:(i + 1) * 128]
    print("part%d" % i, e[:16].hex(), struct.unpack_from("<Q", e, 32)[0],
          struct.unpack_from("<Q", e, 40)[0],
          e[56:72].decode("utf-16-le").rstrip("\0"))
root_end = struct.unpack_from("<Q", arr[128:256], 40)[0]
print("tail_free_blocks", n - 1 - root_end)
EOF
cat "$OUT/gpt.txt" | sed 's/^/        /'
has "$OUT/gpt.txt" "mbr_sig True" "protective MBR carries 0x55AA"
has "$OUT/gpt.txt" "mbr_typ 0xee" "protective MBR carries exactly type 0xEE"
has "$OUT/gpt.txt" "magic EFI PART" "GPT header carries EFI PART"
has "$OUT/gpt.txt" "hdr_crc_ok True" "header CRC32, recomputed with zlib"
has "$OUT/gpt.txt" "arr_crc_ok True" "entry array CRC32, recomputed with zlib"
has "$OUT/gpt.txt" "bak_magic EFI PART" "the backup at the end of the disk exists"
has "$OUT/gpt.txt" "bak_crc_ok True" "backup header CRC32 matches"
has "$OUT/gpt.txt" "bak_arr_equal True" "the backup array equals the primary byte for byte"
has "$OUT/gpt.txt" "part0 28732ac11ff8d211ba4b00a0c93ec93b" "partition 0 carries the EFI type"
has "$OUT/gpt.txt" "part1 4d55534f464f01538e756d6f72694f53" "partition 1 carries the OFS type"

tail_free=$(awk '$1=="tail_free_blocks"{print $2}' "$OUT/gpt.txt")
num "blocks free after the root partition (standby image 4096 + GPT backup 33)" "$tail_free" ge 4129

# FAT32 checked with foreign tools
if command -v fsck.fat > /dev/null; then
    fsck.fat -n "$OUT/ziel.img@@1048576" > "$OUT/fsck.txt" 2>&1
    dd if="$OUT/ziel.img" of="$OUT/esp.img" bs=512 skip=2048 count=70000 \
        status=none
    fsck.fat -n "$OUT/esp.img" > "$OUT/fsck.txt" 2>&1
    rcf=$?
    sed 's/^/        /' "$OUT/fsck.txt" | head -6
    num "fsck.fat on the EFI partition" "$rcf" eq 0
fi
mdir -i "$OUT/ziel.img@@1048576" ::/EFI/BOOT > "$OUT/mdir.txt" 2>&1
has "$OUT/mdir.txt" "BOOTX64  EFI" "the boot loader is in /EFI/BOOT"
mcopy -n -o -i "$OUT/ziel.img@@1048576" ::/osum.mb "$OUT/back-k.mb" 2>/dev/null
mcopy -n -o -i "$OUT/ziel.img@@1048576" ::/EFI/BOOT/BOOTX64.EFI "$OUT/back-l.efi" 2>/dev/null
if cmp -s "$OUT/k.mb" "$OUT/back-k.mb"; then
    ok "the kernel on the EFI partition is byte for byte the built one ($(stat -c%s "$OUT/k.mb"))"
else bad "the kernel on the EFI partition differs"; fi
if cmp -s "$OUT/osboot.efi" "$OUT/back-l.efi"; then
    ok "the boot loader is byte for byte the built one ($(stat -c%s "$OUT/osboot.efi"))"
else bad "the boot loader differs"; fi

python3 - "$OUT/ziel.img" 72048 "$OUT/root.img" <<'EOF'
import struct, sys
f = open(sys.argv[1], "rb"); f.seek(int(sys.argv[2]) * 512)
sb = f.read(512)
blocks = struct.unpack_from("<Q", sb, 16)[0]
if blocks < 64 or blocks > 4000000:
    blocks = 4096
f.seek(int(sys.argv[2]) * 512)
open(sys.argv[3], "wb").write(f.read(blocks * 512))
EOF
bash tools/mkfsfi/mkfs.sh list "$OUT/root.img" > "$OUT/root.txt" 2>&1
head -1 "$OUT/root.txt" | sed 's/^/        /'
has "$OUT/root.txt" "/bin/opk" "the root file system on the partition has /bin/opk"
has "$OUT/root.txt" "/boot/osum.mb" "and the kernel in /boot"
root_blocks=$(grep -aoE 'blocks=[0-9]+' "$OUT/root.txt" | head -1 | sed 's/.*=//')
equals "the superblock of the partition names the grown size" "$root_blocks" "$grown"

echo
echo "== 3. the start FROM THE DISK, without ISO and without module =="

rc=$(boot boot platte "" 600)
equals "start from disk via OVMF: exit code" "$rc" "21"
has "$OUT/boot.txt" "osum: rootpart=1" "the root comes from partition 1"
has "$OUT/boot.txt" "osum: mount=1" "it is mounted"
lacks "$OUT/boot.txt" "osum: from module" "CONTROL RUN: NO boot module was involved"
has "$OUT/boot.txt" "osum: bin " "the userland is on it"
first=$(grep -aoE 'first=[0-9]+' "$OUT/boot.txt" | head -1 | sed 's/.*=//')
equals "first block of the root partition" "$first" "72048"

cp -f "$OUT/ziel.img" "$OUT/kaputt.img"
python3 - "$OUT/kaputt.img" > "$OUT/kaputt-crc.txt" <<'EOF'
import struct, sys, zlib
at = 1024 + 128 + 32          # entry 1, field "first block"
f = open(sys.argv[1], "r+b")
f.seek(at); b = f.read(1)
f.seek(at); f.write(bytes([b[0] ^ 0x10])); f.flush()
f.seek(512); h = f.read(92)
f.seek(1024); arr = f.read(128 * 128)
print("arr_crc_broken", struct.unpack_from("<I", h, 88)[0] != zlib.crc32(arr))
f.close()
EOF
cat "$OUT/kaputt-crc.txt" | sed 's/^/        /'
has "$OUT/kaputt-crc.txt" "arr_crc_broken True" "the control run really broke the checksum"
cp -f "$OUT/ziel.img" "$OUT/good.img"
rc=$(boot roh roh "" 600)
equals "start without firmware and module: exit code" "$rc" "21"
has "$OUT/roh.txt" "osum: rootpart=1" "the root comes from partition 1 this way too"
lacks "$OUT/roh.txt" "osum: from module" "and again without a boot module"

mv -f "$OUT/kaputt.img" "$OUT/ziel.img"
rc=$(boot kaputt roh "" 600)
if grep -qaF "osum: rootpart=" "$OUT/kaputt.txt"; then
    bad "CONTROL RUN: with wrong CRC32 the root was found anyway"
else
    ok "CONTROL RUN: a flipped byte in the GPT header, and the root is NOT found"
fi
has "$OUT/kaputt.txt" "part: gpt crc mismatch" "the kernel says why it rejects the table"
has "$OUT/kaputt.txt" "osum: no ofs partition" "and that it finds no root partition"
cp -f "$OUT/ziel.img" "$OUT/kaputt-uefi.img"
rc=$(boot repair platte "" 600)
if grep -qaF "osum: rootpart=" "$OUT/repair.txt"; then
    ok "FINDING: via OVMF the same broken disk starts -- the firmware repairs the GPT from the backup"
else
    ok "via OVMF the broken disk does not start either"
fi
mv -f "$OUT/good.img" "$OUT/ziel.img"

echo
echo "== 4. that writing survives the run =="

rc=$(boot write platte "echo this-line-survives > /etc/proof.txt;cat /etc/proof.txt;exit" 600)
equals "writing: exit code" "$rc" "21"
has "$OUT/write.txt" "this-line-survives" "the file is readable in the same run"
rc=$(boot again platte "cat /etc/proof.txt;exit" 600)
has "$OUT/again.txt" "this-line-survives" "and still after a REBOOT"
python3 - "$OUT/ziel.img" 72048 "$OUT/root2.img" <<'EOF'
import struct, sys
f = open(sys.argv[1], "rb"); f.seek(int(sys.argv[2]) * 512)
sb = f.read(512)
blocks = struct.unpack_from("<Q", sb, 16)[0]
if blocks < 64 or blocks > 4000000:
    blocks = 8192
f.seek(int(sys.argv[2]) * 512)
open(sys.argv[3], "wb").write(f.read(blocks * 512))
EOF
bash tools/mkfsfi/mkfs.sh cat "$OUT/root2.img" /etc/proof.txt > "$OUT/proof.txt" 2>&1
has "$OUT/proof.txt" "this-line-survives" "and the HOST reads it from the image file"

echo
echo "== 5. the package path on the device =="

h1=$(python3 -c "
import sys
for line in open('$OUT/quelle1/INDEX'):
    print(line.split(chr(9))[2])" 2>/dev/null | head -1)
h2=$(python3 -c "
import sys
for line in open('$OUT/quelle2/INDEX'):
    print(line.split(chr(9))[2])" 2>/dev/null | head -1)
echo "        hallo 1.0.0 = ${h1:0:16}"
echo "        hallo 2.0.0 = ${h2:0:16}"

rc=$(boot pak1 platte "opk install /quelle1/hallo-1.opk;opk list;/apps/hallo.osp/start;opk verify;exit" 600)
equals "install: exit code" "$rc" "21"
has "$OUT/pak1.txt" "opk: installed hallo" "opk reports the installation"
has "$OUT/pak1.txt" "paket-hallo fassung 1" "the installed package RUNS from /apps"
has "$OUT/pak1.txt" "${h1:0:12}" "the list names exactly the hash the host computed"

rc=$(boot pak2 platte "opk update hallo --source /quelle2;opk list;exit" 600)
has "$OUT/pak2.txt" "opk: installed hallo" "update accepts the new version"
has "$OUT/pak2.txt" "${h2:0:12}" "and the list names the hash from the source INDEX"

rc=$(boot pak3 platte "/apps/hallo.osp/start;opk generations;exit" 600)
has "$OUT/pak3.txt" "paket-hallo fassung 2" "after the REBOOT the new version runs"
has "$OUT/pak3.txt" "generation 1" "there are two generations"

rc=$(boot pak4 platte "opk rollback 0;/apps/hallo.osp/start;opk list;exit" 600)
has "$OUT/pak4.txt" "opk: rolled back to 0" "one generation back"
has "$OUT/pak4.txt" "paket-hallo fassung 1" "and the OLD version runs again"
has "$OUT/pak4.txt" "${h1:0:12}" "the list names the old hash again"

cp -f "$OUT/pak/hallo-1.opk" "$OUT/kaputt.opk"
python3 - "$OUT/kaputt.opk" <<'EOF'
import sys
f = open(sys.argv[1], "r+b"); f.seek(200)
b = f.read(1); f.seek(200); f.write(bytes([b[0] ^ 0x40]))
EOF
cp -f "$OUT/pak/hallo-2.opk" "$OUT/falsch.opk"
python3 tools/update/signpak.py "$OUT/geheim.key" "$OUT/kaputt.opk" \
    > "$OUT/kaputt.sig.log" 2>&1 || { cat "$OUT/kaputt.sig.log"; exit 1; }
KAPUTT="$OUT/kaputt.opk" FALSCH="$OUT/falsch.opk" \
    EXTRA="/quelle1/kaputt.opk=$OUT/kaputt.opk /quelle1/kaputt.opk.sig=$OUT/kaputt.opk.sig /quelle1/falsch.opk=$OUT/falsch.opk" \
    bash tools/install/build.sh "$OUT" > "$OUT/bauen2.log" 2>&1
blank_disk
rc=$(boot ginst iso "install /dev/hda --yes;exit" 900)
rc=$(boot gpak platte "opk install /quelle1/kaputt.opk;opk install /quelle1/hallo-1.opk;opk update hallo --source /quelle1;exit" 600)
has "$OUT/gpak.txt" "opk: checksum wrong" "CONTROL RUN: a flipped byte in the package is rejected"
has "$OUT/gpak.txt" "opk: installed hallo" "CONTROL of the control run: the INTACT package is accepted"

echo
echo "== 6. the power failure =="
cp -f "$OUT/ziel.img" "$OUT/before-cut.img"
rc=$(boot spak platte "opk install /quelle1/hallo-1.opk;exit" 600)
has "$OUT/spak.txt" "opk: installed hallo" "starting point: version 1 installed"
cp -f "$OUT/ziel.img" "$OUT/basis.img"

# Kills the guest `ms` after the update command shows up, then checks what boots.
power_cut() { # ms
    local ms=$1 pid i=0 mounted=0 listed="" version
    cp -f "$OUT/basis.img" "$OUT/ziel.img"
    OUT="$OUT" bash tools/install/oneshot.sh cut-$ms platte \
        "opk update hallo --source /quelle2;exit" 600 > /dev/null 2>&1 &
    pid=$!
    while [ $i -lt 900 ]; do
        grep -qa "opk update" "$OUT/cut-$ms.txt" 2>/dev/null && break
        kill -0 $pid 2>/dev/null || break
        sleep 0.1
        i=$((i + 1))
    done
    python3 -c "import time; time.sleep($ms / 1000.0)"
    osum_kill_tree $pid KILL
    wait $pid 2>/dev/null
    cuts=$((cuts + 1))
    rc=$(boot after-$ms platte "opk list;/apps/hallo.osp/start;opk verify;exit" 600)
    grep -qaF "osum: mount=1" "$OUT/after-$ms.txt" && mounted=1
    grep -qaF "${h1:0:12}" "$OUT/after-$ms.txt" && listed="old"
    grep -qaF "${h2:0:12}" "$OUT/after-$ms.txt" && listed="new"
    version=$(grep -aoE 'paket-hallo fassung [0-9]' "$OUT/after-$ms.txt" | head -1)
    if [ "$mounted" = 1 ] && [ -n "$listed" ]; then
        survived=$((survived + 1))
        ok "power failure after ${ms} ms: starts, list=$listed, runs: ${version:-(nothing)}"
    else
        bad "power failure after ${ms} ms: mounted=$mounted list='${listed:-none}'"
    fi
}

cuts=0
survived=0
for ms in 300 700 1200 1800 2600 3600; do
    power_cut "$ms"
done
num "power failures the system survived" "$survived" eq "$cuts"
cp -f "$OUT/before-cut.img" "$OUT/ziel.img"

echo
echo "== 7. the balance =="
printf '  %d checks, %d failures\n' "$((pass + fail))" "$fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
