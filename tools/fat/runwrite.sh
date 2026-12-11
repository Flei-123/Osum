#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/fat/runwrite.sh -- gate `fatrun`: FAT32 data writes leave as runs, not one command per sector.
#
# Every FAT data sector used to be its own WRITE + FLUSH after a zeroing pass over each new cluster; on the
# Surface NVMe one 4 KiB write then held the fs lock (irqs off) for up to 2 s. kernel/fs/fatrun.fi queues the
# consecutive sectors of one write and sends them as one run; clusters that are overwritten in full are not
# zeroed first. This gate copies files onto FAT32 volumes (512-byte and 2 KiB clusters, the ESP geometries; over IDE
# and over a QEMU NVMe controller like the Surface disk),
# checks the bytes on the disk from the host (mtools + fsck.fat) and counts block writes in /proc/diskstats.
# Counter-proof: the build before the change (FATRUN_OLD_REF) issues one write per sector (ios ~ sectors).
# The copies use /bin/cp, which writes 4096 B per call like the gate's block writer used to.
#
# Second part: a copy onto a volume that runs full must fail (short write, cp exit code 1), keep the bytes that did
# fit, and leave fsck.fat clean. Counter-proof: the build before the change (FATRUN_OLD_REF) reports success and
# the file size claims bytes that are not on the disk.
#
#   bash tools/fat/runwrite.sh [NEW.img [OLD.img]]    (kernel images skip the builds)
# Run under heavy: /root/jarvis/bin/heavy bash tools/fat/runwrite.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
. tools/lib/qemu.sh
. tools/lib/summary.sh; summary_begin FATRUN
for t in mkfs.fat fsck.fat mcopy sfdisk python3; do
    command -v "$t" >/dev/null 2>&1 || { echo "FATRUN: $t missing"; exit 1; }
done
W=$(mktemp -d)
trap 'summary_guard; git worktree remove --force "$W/old" >/dev/null 2>&1; [ -n "${FATRUN_KEEP:-}" ] && echo "work dir kept: $W" || rm -rf "$W"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
. tools/lib/firnenv.sh
OLD_REF=${FATRUN_OLD_REF:-3e53c680b}
PROGS="sh cat echo cp cpblock mount umount"
# Sizes: whole clusters (1 MiB), a tail that ends inside a sector (100003), less than one sector (700).
BIG=1048576; ODD=100003; SMALL=700
# Run writes must send at most this many block writes per 100 sectors; one write per sector would be 100.
MAX_IOS_PER_100=60
# Clusters left free on the volume of the full-disk case: the copy of BIG needs far more.
FULL_LEFT_CLUSTERS=64

echo "== 1. build =="
mkdir -p "$W/bin"
bash tools/sync/build.sh "$W/bin" 0 $PROGS > "$W/b.txt" 2>&1 && ok "programs build" || { bad "programs"; head -10 "$W/b.txt"; summary_emit "$pass" "$fail"; exit 1; }
NEWK=${1:-}; OLDK=${2:-}
if [ -z "$NEWK" ]; then
    NEWK="$W/k-new.img"
    ./tools/build-kernel.sh "$NEWK" --stufe 0 > "$W/kn.txt" 2>&1 || { bad "kernel"; tail -5 "$W/kn.txt"; summary_emit "$pass" "$fail"; exit 1; }
fi
ok "kernel with the run writer"
if [ -z "$OLDK" ]; then
    OLDK="$W/k-old.img"
    git worktree add --detach "$W/old" "$OLD_REF" > "$W/wt.txt" 2>&1 \
        && (cd "$W/old" && ./tools/build-kernel.sh "$OLDK" --stufe 0 > "$W/ko.txt" 2>&1) || { bad "old kernel ($OLD_REF)"; tail -5 "$W/ko.txt"; OLDK=""; }
fi

for n in big odd small; do
    eval "size=\$$(echo $n | tr a-z A-Z)"
    python3 -I - "$W/$n.bin" "$size" <<'PYEOF'
import sys
n = int(sys.argv[2]); out = bytearray(); x = 4242
while len(out) < n:
    x = (x * 1103515245 + 12345) & 0x7FFFFFFF
    out += x.to_bytes(4, "little")
open(sys.argv[1], "wb").write(bytes(out[:n]))
PYEOF
done
# $1 script name, $2 disk name for /dev/wlock and /proc/diskstats, $3 partition device, $4 command that brings the disk up
make_script() {
    cat > "$W/$1.sh" <<SEOF
$4
echo "unlock $2" > /dev/wlock
umount /mnt
mount $3 /mnt vfat
echo "@@mount-rc=\$?"
cat /proc/diskstats
echo @@before
cp /t/big.bin /mnt/big.bin
cp /t/odd.bin /mnt/odd.bin
cp /t/small.bin /mnt/small.bin
cat /proc/diskstats
echo @@after
umount /mnt
echo @@end
SEOF
}
# A copy that outgrows the volume: the status of every cp is printed, the host reads the volume afterwards.
cat > "$W/full.sh" <<'SEOF'
echo "unlock hdb" > /dev/wlock
umount /mnt
mount /dev/hdb1 /mnt vfat
echo "@@mount-rc=$?"
cp /t/big.bin /mnt/big.bin
echo "@@cp-big-rc=$?"
cp /t/small.bin /mnt/small.bin
echo "@@cp-small-rc=$?"
umount /mnt
echo @@end
SEOF
make_script ide hdb /dev/hdb1 "echo ide disk"
make_script nvme nvme0 /dev/nvme0p1 "cpblock up"
MKARGS=""
for p in $PROGS; do MKARGS="$MKARGS /bin/$p=$W/bin/$p.elf"; done
bash tools/mkfsfi/mkfs.sh build "$W/root.img" 20000 /bin/ /proc/ /dev/ /mnt/ /t/ $MKARGS \
    "/t/ide.sh=$W/ide.sh" "/t/full.sh=$W/full.sh" "/t/nvme.sh=$W/nvme.sh" "/t/big.bin=$W/big.bin" "/t/odd.bin=$W/odd.bin" "/t/small.bin=$W/small.bin" \
    > "$W/mkfs.txt" 2>&1 || { bad "root image"; tail -3 "$W/mkfs.txt"; summary_emit "$pass" "$fail"; exit 1; }

# Fills a fresh FAT32 volume with one file until $2 clusters are free (the free count comes from FSInfo).
fill_volume() {
    local fs=$1 left=$2 bytes
    bytes=$(python3 -I - "$fs" "$left" <<'PYEOF'
import struct, sys
f = open(sys.argv[1], "rb"); boot = f.read(512)
bps, spc = struct.unpack_from("<HB", boot, 11); fsinfo = struct.unpack_from("<H", boot, 48)[0]
f.seek(fsinfo * bps + 488); free = struct.unpack("<I", f.read(4))[0]
print((free - int(sys.argv[2])) * spc * bps)
PYEOF
    )
    head -c "$bytes" /dev/zero > "$W/filler.bin"
    mcopy -i "$fs" "$W/filler.bin" ::FILLER.BIN 2>/dev/null; local rc=$?
    rm -f "$W/filler.bin"
    return $rc
}

# $1 name, $2 mkfs.fat cluster sectors, $3 volume MiB, $4 kernel, $5 ide|nvme (how the guest sees the disk),
# $6 guest script (default: the kind's), $7 clusters left free by fill_volume (default: volume stays empty)
run_case() {
    local name=$1 spc=$2 mib=$3 kernel=$4 kind=${5:-ide} script=${6:-${5:-ide}} left=${7:-}
    dd if=/dev/null of="$W/$name.fs" bs=1M seek="$mib" 2>/dev/null
    mkfs.fat -F 32 -s "$spc" "$W/$name.fs" >/dev/null 2>&1 || { bad "$name: mkfs.fat"; return 1; }
    if [ -n "$left" ]; then fill_volume "$W/$name.fs" "$left" || { bad "$name: filling the volume"; return 1; }; fi
    dd if=/dev/null of="$W/$name.img" bs=1M seek=$((mib + 2)) 2>/dev/null
    printf 'label: dos\nstart=2048, type=c\n' | sfdisk "$W/$name.img" >/dev/null 2>&1
    dd if="$W/$name.fs" of="$W/$name.img" bs=512 seek=2048 conv=notrunc status=none
    rm -f "$W/$name.fs"
    local acc=""; [ "$OSUM_QEMU_ACCEL" = kvm ] && acc="-cpu host"
    local disk=(-drive "file=$W/$name.img,format=raw,if=ide,index=1")
    [ "$kind" = nvme ] && disk=(-drive "file=$W/$name.img,format=raw,if=none,id=nv0" -device nvme,drive=nv0,serial=fatrun)
    timeout 600 $QEMU_X86 $acc -kernel "$kernel" -m 512 \
        -append "osum nokbd vfs script=sh /t/$script.sh;exit" \
        -serial "file:$W/$name.ser" -display none -no-reboot \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 \
        -drive "file=$W/root.img,format=raw,if=ide,index=0,snapshot=on" \
        "${disk[@]}" >/dev/null 2>&1
    tr -d '\r\000' < "$W/$name.ser" > "$W/$name.txt"
}

check_case() {
    local name=$1 label=$2 expect_batched=$3 disk=${4:-hdb}
    grep -aq '@@mount-rc=0' "$W/$name.txt" && ok "$label: FAT32 mounted" || { bad "$label: mount failed"; grep -a -n "@@\|mount\|wlock\|hdb" "$W/$name.txt" | head -12; return; }
    grep -aq '^@@end' "$W/$name.txt" && ok "$label: guest script finished" || bad "$label: guest script did not finish"
    local b a
    b=$(awk -v d=" $disk " '/^@@before/ {exit} index($0, d) {row=$0} END {print row}' "$W/$name.txt")
    a=$(awk -v d=" $disk " '/^@@after/ {exit} /^@@before/ {seen=1} seen && index($0, d) {row=$0} END {print row}' "$W/$name.txt")
    local ios sec
    ios=$(python3 -I -c 'import sys; b=sys.argv[1].split(); a=sys.argv[2].split(); print(int(a[7])-int(b[7]))' "$b" "$a" 2>/dev/null)
    sec=$(python3 -I -c 'import sys; b=sys.argv[1].split(); a=sys.argv[2].split(); print(int(a[9])-int(b[9]))' "$b" "$a" 2>/dev/null)
    if [ -z "$ios" ] || [ -z "$sec" ] || [ "$sec" -le 0 ]; then bad "$label: no $disk counters in /proc/diskstats ($b | $a)"; return; fi
    printf '        %s: %s block writes for %s sectors\n' "$label" "$ios" "$sec"
    local per100=$((ios * 100 / sec))
    if [ "$expect_batched" = yes ]; then
        [ "$per100" -le "$MAX_IOS_PER_100" ] && ok "$label: $per100 writes per 100 sectors (runs)" || bad "$label: $per100 writes per 100 sectors, expected <= $MAX_IOS_PER_100"
    else
        [ "$per100" -gt "$MAX_IOS_PER_100" ] && ok "$label: old build writes sector by sector ($per100 per 100 sectors)" || bad "$label: old build is already batched ($per100 per 100 sectors)"
    fi
}

# Bytes on the disk, read back by the host tools, must equal the sources; the volume must be clean.
check_disk() {
    local name=$1 label=$2 f
    for f in big odd small; do
        mcopy -n -i "$W/$name.img@@1048576" "::$f.bin" "$W/$name-$f.out" 2>/dev/null
        cmp -s "$W/$f.bin" "$W/$name-$f.out" && ok "$label: $f.bin identical on the disk" || bad "$label: $f.bin differs on the disk"
    done
    dd if="$W/$name.img" of="$W/$name.part" bs=512 skip=2048 status=none
    fsck.fat -n "$W/$name.part" > "$W/$name.fsck" 2>&1 && ok "$label: fsck.fat clean" || { bad "$label: fsck.fat"; head -5 "$W/$name.fsck"; }
    rm -f "$W/$name.part" "$W/$name"-*.out
}

echo "== 2. new kernel: runs, bytes, volume =="
run_case n1 1 40 "$NEWK"
check_case n1 "spc 1 (512-byte clusters)" yes
check_disk n1 "spc 1"
run_case n4 4 150 "$NEWK"
check_case n4 "spc 4 (2 KiB clusters, ESP geometry)" yes
check_disk n4 "spc 4"

run_case nn 4 150 "$NEWK" nvme
check_case nn "NVMe, spc 4" yes nvme0
check_disk nn "NVMe, spc 4"

# The volume is full: cp must fail with a short file whose bytes are the start of the source, volume clean.
# $1 case name, $2 label, $3 yes|no (yes: the build under test, no: the old build that reports success)
check_full() {
    local name=$1 label=$2 fixed=$3 rc size
    grep -aq '@@mount-rc=0' "$W/$name.txt" && ok "$label: FAT32 mounted" || { bad "$label: mount failed"; return; }
    grep -aq '^@@end' "$W/$name.txt" && ok "$label: guest script finished" || bad "$label: guest script did not finish"
    rc=$(sed -n 's/^@@cp-big-rc=//p' "$W/$name.txt" | head -1)
    dd if="$W/$name.img" of="$W/$name.part" bs=512 skip=2048 status=none
    if [ "$fixed" = yes ]; then
        [ -n "$rc" ] && [ "$rc" != 0 ] && ok "$label: cp of a file larger than the free space fails (rc=$rc)" || bad "$label: cp reported rc='$rc' on a full volume"
        mcopy -n -i "$W/$name.img@@1048576" "::big.bin" "$W/$name-big.out" 2>/dev/null
        size=$(stat -c %s "$W/$name-big.out" 2>/dev/null || echo 0)
        printf '        %s: big.bin holds %s of %s bytes\n' "$label" "$size" "$BIG"
        [ "$size" -gt 0 ] && [ "$size" -le $((FULL_LEFT_CLUSTERS * 512)) ] && ok "$label: the file keeps only what fit on the disk" || bad "$label: file size $size"
        cmp -s -n "$size" "$W/big.bin" "$W/$name-big.out" && ok "$label: the stored bytes equal the start of the source" || bad "$label: stored bytes differ"
        fsck.fat -n "$W/$name.part" > "$W/$name.fsck" 2>&1 && ok "$label: fsck.fat clean" || { bad "$label: fsck.fat"; head -5 "$W/$name.fsck"; }
    else
        [ "$rc" = 0 ] && ok "$label: old build reports success for data that was not written (rc=0)" || bad "$label: old build reported rc='$rc'"
        fsck.fat -n "$W/$name.part" > "$W/$name.fsck" 2>&1 && bad "$label: old volume is clean (no lost data seen)" || ok "$label: old build left a file bigger than its data (fsck.fat complains)"
    fi
    rm -f "$W/$name.part" "$W/$name"-*.out
}

echo "== 3. full volume =="
run_case f1 1 40 "$NEWK" ide full "$FULL_LEFT_CLUSTERS"
check_full f1 "full volume, spc 1" yes

echo "== 4. counter-proof: the build before the change writes one command per sector =="
if [ -n "$OLDK" ]; then
    run_case o4 4 150 "$OLDK"
    check_case o4 "old build, spc 4" no
    check_disk o4 "old build, spc 4"
    run_case on 4 150 "$OLDK" nvme
    check_case on "old build, NVMe, spc 4" no nvme0
    check_disk on "old build, NVMe, spc 4"
    run_case of 1 40 "$OLDK" ide full "$FULL_LEFT_CLUSTERS"
    check_full of "old build, full volume" no
fi
summary_emit "$pass" "$fail" 30
