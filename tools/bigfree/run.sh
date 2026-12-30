#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `bigfree`: giving back more blocks than one journal transaction holds (512 bitmap blocks, about 1 GiB).
# Every way of doing that runs in QEMU on a fresh journaled volume; the host then checks the volume.
#
# BIGFREE_CASES="remove reopen"  BIGFREE_KEEP=<dir>
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
. tools/lib/firnenv.sh
export FIRNLIB="$(pwd)/lib"

FILE_MIB=1200
HALF_MIB=600
ROOT_BLOCKS=5400000
PART_BLOCKS=2700000
LIMIT=${BIGFREE_TIMEOUT:-900}
CASES=${BIGFREE_CASES:-remove reopen empty shrink rename pair foreign}
PROGS="sh cat echo rm mv sync mount umount"

pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
finish() { echo "BIGFREE: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit; }
die() { bad "$1"; tail -15 "$2" | sed 's/^/        /'; finish; }

for tool in qemu-system-x86_64 python3 sfdisk; do
    command -v "$tool" > /dev/null 2>&1 || { echo "BIGFREE: skipped, $tool is missing"; exit 0; }
done

T=$(mktemp -d)
cleanup() {
    [ -z "${BIGFREE_KEEP:-}" ] || cp "$T"/*.log "$T"/*.out "$BIGFREE_KEEP/" 2> /dev/null
    rm -rf "$T"
}
trap cleanup EXIT

echo "== 1. build =="
mkdir -p "$T/bin" "$T/src"
cp -r kernel/user/. "$T/src/"
cp tools/bigfree/resize.fi "$T/src/"
USRC="$T/src" bash tools/sync/build.sh "$T/bin" 0 $PROGS resize > "$T/progs.log" 2>&1 || die "programs" "$T/progs.log"
bash tools/build-kernel.sh "$T/kernel.img" --stufe 0 > "$T/kernel.log" 2>&1 || die "kernel" "$T/kernel.log"
ok "kernel and programs"

echo "== 2. volumes =="
python3 -c 'import sys
for path, mib in ((sys.argv[1], int(sys.argv[3])), (sys.argv[2], int(sys.argv[4]))):
    with open(path, "wb") as f:
        f.seek(mib * 1048576 - 1)
        f.write(b"\0")' "$T/file.bin" "$T/half.bin" "$FILE_MIB" "$HALF_MIB"
printf 'small-file\n' > "$T/small.txt"

# guest_script <case> <command> ...: the marker written first shows that unrelated work is not lost with the release.
guest_script() {
    local name=$1
    shift
    { echo 'echo ==BEGIN=='; echo 'echo alive > /alive'; printf '%s\n' "$@"; echo 'sync'; echo 'echo ==DONE=='; } > "$T/$name.sh"
}
guest_script remove 'rm /big/file'
guest_script reopen 'echo new > /big/file'
guest_script empty 'resize /big/file 0'
guest_script shrink 'resize /big/file 1048576'
guest_script rename 'mv /big/small /big/file'
guest_script pair 'rm /tree/a' 'rm /tree/b'
guest_script foreign 'mount /dev/hdb1 /mnt ofs' 'rm /mnt/big/file' 'umount /mnt'

SPEC=(/bin/ /t/ /proc/ /dev/ /mnt/ /big/ /tree/ "/big/file=$T/file.bin" "/big/small=$T/small.txt"
    "/tree/a=$T/half.bin" "/tree/b=$T/half.bin")
for p in $PROGS resize; do SPEC+=("/bin/$p=$T/bin/$p.elf"); done
for c in remove reopen empty shrink rename pair foreign; do SPEC+=("/t/$c.sh=$T/$c.sh"); done
bash tools/mkfsfi/mkfs.sh build "$T/root.img" "$ROOT_BLOCKS" --v3 --journal "${SPEC[@]}" \
    > "$T/mkfs.log" 2>&1 || die "root volume" "$T/mkfs.log"
bash tools/mkfsfi/mkfs.sh build "$T/part.img" "$PART_BLOCKS" --v3 --journal /big/ "/big/file=$T/file.bin" \
    > "$T/mkfs-part.log" 2>&1 || die "second volume" "$T/mkfs-part.log"
python3 -c 'import sys
with open(sys.argv[1], "wb") as f:
    f.seek((2048 + int(sys.argv[2]) + 64) * 512 - 1)
    f.write(b"\0")' "$T/second.img" "$PART_BLOCKS"
printf 'label: dos\nstart=2048, size=%s, type=83\n' "$PART_BLOCKS" | sfdisk "$T/second.img" > /dev/null 2>&1
dd if="$T/part.img" of="$T/second.img" bs=1M seek=1 conv=notrunc,sparse status=none
rm -f "$T/part.img" "$T/file.bin" "$T/half.bin"
ok "volumes built"

ACCEL=""
[ "$OSUM_QEMU_ACCEL" = kvm ] && ACCEL="-cpu host"

boot() {
    local name=$1
    cp --sparse=always "$T/root.img" "$T/live.img"
    cp --sparse=always "$T/second.img" "$T/live2.img"
    timeout "$LIMIT" $QEMU_X86 $ACCEL -kernel "$T/kernel.img" -m 1024 \
        -append "osum nokbd vfs nowlock script=sh /t/$name.sh;exit" \
        -serial "file:$T/$name.log" -display none -no-reboot \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 \
        -drive "file=$T/live.img,format=raw,if=ide,index=0,cache=unsafe" \
        -drive "file=$T/live2.img,format=raw,if=ide,index=1,cache=unsafe" > "$T/$name.qemu.log" 2>&1
    tr -d '\000' < "$T/$name.log" > "$T/$name.out"
}

# expect <case> <image> <expectation> ...
expect() {
    local name=$1 image=$2
    shift 2
    if python3 -I tools/bigfree/verify.py "$image" "$@" > "$T/$name.check" 2>&1; then
        ok "$name: volume clean, result on disk"
    else
        bad "$name: $(tail -1 "$T/$name.check")"
    fi
}

echo "== 3. release more than one transaction holds =="
for c in $CASES; do
    started=$SECONDS
    boot "$c"
    grep -qa '^==DONE==' "$T/$c.out" || bad "$c: the guest did not finish"
    # The boot self-tests fault on purpose, so user faults only count once the script runs.
    { grep -qa 'KERNEL PANIC' "$T/$c.out" || sed -n '/^==BEGIN==/,$p' "$T/$c.out" | grep -qa 'user fault'; } \
        && bad "$c: panic or fault in the log"
    case "$c" in
        remove)  expect "$c" "$T/live.img" text:/alive=alive gone:/big/file ;;
        reopen)  expect "$c" "$T/live.img" text:/alive=alive text:/big/file=new size:/big/file=4 ;;
        empty)   expect "$c" "$T/live.img" text:/alive=alive size:/big/file=0 ;;
        shrink)  expect "$c" "$T/live.img" text:/alive=alive size:/big/file=1048576 ;;
        rename)  expect "$c" "$T/live.img" text:/alive=alive gone:/big/small text:/big/file=small-file ;;
        pair)    expect "$c" "$T/live.img" text:/alive=alive gone:/tree/a gone:/tree/b ;;
        foreign)
            dd if="$T/live2.img" of="$T/part.img" bs=1M skip=1 conv=sparse status=none
            expect "$c" "$T/part.img" gone:/big/file
            rm -f "$T/part.img" ;;
    esac
    echo "  $c took $((SECONDS - started)) s"
done
finish
