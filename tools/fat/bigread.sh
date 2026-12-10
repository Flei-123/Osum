#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/fat/bigread.sh -- r1403: big files on a FAT32 USB stick must read back
# complete (sha-256 equal to the host's), again and again, also after many
# open/close cycles and after read errors; a big file written by the OS must
# read back equal (OS and Linux/mtools).
#
# The stick copies the universal image's ESP (tools/usbimg/build.sh): FAT32,
# 146 MiB, 4 sectors per cluster, mounted under /medien/usb0 over xHCI.
#   clean: ROUNDS read rounds, then cp through the wlock + fsck.fat.
#   flaky: QEMU blkdebug fails reads of osum.mb/wlan.cnf data, a FAT sector of
#          root.img's chain and the /small directory until the first write.
#          Before: no sha may be wrong (an error is fine). After: all equal.
#
#   bash tools/fat/bigread.sh [kernel.mb]     (no argument: build the tree's kernel)
# Env: BR_ROUNDS (clean read rounds, default 3), BR_SMALL (small files, default 48).
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
. tools/lib/firnenv.sh
ULD=kernel/user/user.ld
PROGS="sh cat echo ls cp wc shasum eject"
ROUNDS=${BR_ROUNDS:-3}
SMALL=${BR_SMALL:-48}
ESP_MIB=146
ESP_SPC=4
PART_LBA=2048
KERNEL_BYTES=12400000
ROOTIMG_BYTES=$((80 * 1048576))
U=/medien/usb0

ARB=$(mktemp -d)
. tools/lib/summary.sh; summary_begin BIGREAD
trap 'summary_guard; rm -rf "$ARB"; summary_exit_status || exit 1' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
num() { [ "${2:-0}" = "$3" ] && ok "$1: $2" || bad "$1: ${2:-0}, expected $3"; }

KERN=${1:-}
if [ -z "$KERN" ]; then
    KERN="$ARB/k.mb"
    bash tools/build-kernel.sh "$KERN" > "$ARB/build.log" 2>&1 || { tail -8 "$ARB/build.log"; exit 1; }
fi
as --64 -o "$ARB/crt.o" kernel/user/crt.s
MK=""
for p in $PROGS; do
    "$FIRNC" "kernel/user/$p.fi" -o "$ARB/$p.o" > "$ARB/e$p" 2>&1 || { echo "firnc $p"; head -5 "$ARB/e$p"; exit 1; }
    ld -T "$ULD" --defsym=USER_ENTRY="_F0.u_start" -o "$ARB/$p" "$ARB/crt.o" "$ARB/$p.o" || exit 1
    MK="$MK /bin/$p=$ARB/$p"
done

echo "== stick: FAT32 ${ESP_MIB} MiB, spc $ESP_SPC, osum.mb + root.img + $SMALL small files =="
python3 -I - "$ARB" "$KERNEL_BYTES" "$ROOTIMG_BYTES" "$SMALL" <<'PYEOF'
import os, random, sys
d, kb, rb, small = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4])
rng = random.Random(1403)
open(os.path.join(d, "osum.mb"), "wb").write(rng.randbytes(kb))
open(os.path.join(d, "root.img"), "wb").write(rng.randbytes(rb))
open(os.path.join(d, "wlan.cnf"), "w").write("ssid=gate\npsk=r1403-check\n")
open(os.path.join(d, "bootreg.cfg"), "w").write("default_entry=1\ntry=0\n")
os.makedirs(os.path.join(d, "small"), exist_ok=True)
for i in range(small):
    open(os.path.join(d, "small", "s%02d.txt" % i), "w").write("small file %d\n" % i * (i + 1))
PYEOF
FS="$ARB/esp.fs"; DISK="$ARB/stick.img"
dd if=/dev/null of="$FS" bs=1M seek="$ESP_MIB" 2>/dev/null
mkfs.vfat -F 32 -s "$ESP_SPC" -n OSUMEFI "$FS" >/dev/null 2>&1 || { echo "mkfs.vfat failed"; exit 1; }
mmd -i "$FS" ::/EFI ::/boot ::/small
for f in osum.mb root.img wlan.cnf bootreg.cfg; do mcopy -i "$FS" "$ARB/$f" "::$f" || exit 1; done
mcopy -i "$FS" "$ARB"/small/* ::/small/ || exit 1
fsck.fat -n "$FS" >/dev/null 2>&1 && ok "stick clean before" || bad "stick not clean before"
SHA_K=$(sha256sum < "$ARB/osum.mb" | cut -c1-64)
SHA_R=$(sha256sum < "$ARB/root.img" | cut -c1-64)
SHA_W=$(sha256sum < "$ARB/wlan.cnf" | cut -c1-64)
SHA_B=$(sha256sum < "$ARB/bootreg.cfg" | cut -c1-64)

new_disk() { # out
    dd if=/dev/null of="$1" bs=1M seek=$((ESP_MIB + 2)) 2>/dev/null
    printf 'label: dos\nstart=%s, type=c\n' "$PART_LBA" | sfdisk "$1" >/dev/null 2>&1
    dd if="$FS" of="$1" bs=512 seek="$PART_LBA" conv=notrunc status=none
}
run_case() { # name stick-file script
    bash tools/mkfsfi/mkfs.sh build "$ARB/root-$1.img" 20000 /bin/ /proc/ /dev/ /mnt/ /medien/ /t/ $MK \
        "/t/s.sh=$3" > "$ARB/mkfs-$1.log" 2>&1 || { bad "mkfs for $1"; return 1; }
    printf 'aufzeile k17: hold\nwarte 1\nstecke stk %s\naufzeile wechsel: kommt\nwarte 2\n' "$2" > "$ARB/dreh-$1.txt"
    local t0=$SECONDS
    HP_TIMEOUT=${BR_TIMEOUT:-1500} HP_NACHLAUF=${BR_TAIL:-2800} ARB="$ARB" \
        bash tools/hotplug/lauf.sh "$1" "$KERN" "osum usb usbhold vfs gfx nosched noproc script=sh /t/s.sh;exit" \
        "$ARB/dreh-$1.txt" -drive "file=$ARB/root-$1.img,format=raw,if=ide,index=0" \
        -device qemu-xhci,id=xhci > "$ARB/$1.lauf" 2>&1 < /dev/null
    tr -d '\r\000' < "$ARB/$1.txt" > "$ARB/$1.out" 2>/dev/null
    num "$1: kernel finished by itself, $((SECONDS - t0)) s" "$(sed -n 's/^RC=//p' "$ARB/$1.lauf" | tail -1)" 21
    grep -aq '@@end' "$ARB/$1.out" && ok "$1: script reached its end" || bad "$1: script did not end"
    grep -aq 'panic\|EXCEPTION' "$ARB/$1.out" && bad "$1: panic/exception on serial" || ok "$1: no panic"
}
sha_count() { grep -ac "^$2  $U/$3\$" "$1"; }
# Any digest line for <file> that is not the host's digest.
sha_wrong() { grep -a "^[0-9a-f]\{64\}  $U/$3\$" "$1" | grep -vc "^$2 "; }

echo "== clean: $ROUNDS read rounds, write back through the wlock =="
{
    for _ in $(seq "$ROUNDS"); do
        echo "shasum $U/osum.mb $U/root.img"
        echo "wc -c $U/osum.mb"
        for i in $(seq 0 $((SMALL - 1))); do printf 'cat %s/small/s%02d.txt >> /dev/null\n' "$U" "$i"; done
        echo "ls $U/small"
    done
    echo "shasum $U/wlan.cnf $U/bootreg.cfg"
    echo 'echo "unlock usb" > /dev/wlock'
    echo "cp $U/osum.mb $U/osum.cp"
    echo "echo @@cp-rc=\$?"
    echo "shasum $U/osum.cp $U/osum.mb $U/root.img"
    echo 'eject 0'
    echo 'echo @@end'
} > "$ARB/clean.sh"
new_disk "$DISK"
run_case clean "$DISK" "$ARB/clean.sh"
S="$ARB/clean.out"
num "osum.mb (12.4 MB) sha equal, rounds" "$(sha_count "$S" "$SHA_K" osum.mb)" $((ROUNDS + 1))
num "root.img (80 MiB) sha equal, rounds" "$(sha_count "$S" "$SHA_R" root.img)" $((ROUNDS + 1))
num "wc -c osum.mb = $KERNEL_BYTES, rounds" "$(grep -ac "^ *$KERNEL_BYTES $U/osum.mb" "$S")" "$ROUNDS"
num "wlan.cnf + bootreg.cfg sha equal" $(( $(sha_count "$S" "$SHA_W" wlan.cnf) + $(sha_count "$S" "$SHA_B" bootreg.cfg) )) 2
num "no 'cannot open'" "$(grep -ac 'cannot open' "$S")" 0
grep -aq '@@cp-rc=0' "$S" && ok "cp of osum.mb onto the stick succeeded" || bad "cp failed"
num "written copy reads back with the same sha (OS)" "$(sha_count "$S" "$SHA_K" osum.cp)" 1
dd if="$DISK" of="$ARB/after.fs" bs=512 skip="$PART_LBA" count=$((ESP_MIB * 2048)) status=none
fsck.fat -n "$ARB/after.fs" > "$ARB/fsck.txt" 2>&1 && ok "fsck.fat clean after" || { bad "fsck.fat not clean"; head -5 "$ARB/fsck.txt"; }
mcopy -i "$ARB/after.fs" ::osum.cp "$ARB/osum.cp.host" 2>/dev/null
[ "$(sha256sum < "$ARB/osum.cp.host" 2>/dev/null | cut -c1-64)" = "$SHA_K" ] \
    && ok "written copy has the same sha under Linux (mtools)" || bad "written copy differs under Linux (mtools)"

echo "== flaky: read errors until the first write, then $((ROUNDS - 1)) rounds =="
MAP="python3 -I tools/fat/fatmap.py $FS $PART_LBA"
{
    for spec in "data /osum.mb 1000" "data /wlan.cnf 0" "fat /root.img 20000" "data /small 0"; do
        printf '[inject-error]\nevent = "read_aio"\nstate = "1"\niotype = "read"\nerrno = "5"\nsector = "%s"\n\n' "$($MAP $spec)"
    done
    # Only an inject rule of the current state resets blkdebug's active list,
    # so state 2 needs one (on a sector past the disk) to retire the errors.
    printf '[inject-error]\nevent = "read_aio"\nstate = "2"\niotype = "read"\nerrno = "5"\nsector = "%s"\n\n' $((ESP_MIB * 4096))
    printf '[set-state]\nevent = "write_aio"\nstate = "1"\nnew_state = "2"\n'
} > "$ARB/flaky.conf"
{
    echo "shasum $U/osum.mb $U/root.img $U/wlan.cnf"
    echo "cat $U/small/s05.txt"
    echo 'echo "unlock usb" > /dev/wlock'
    echo "echo flip >> $U/flip.txt"
    for _ in $(seq 2 "$ROUNDS"); do
        echo "shasum $U/osum.mb $U/root.img $U/wlan.cnf"
        echo "cat $U/small/s05.txt"
    done
    echo 'eject 0'
    echo 'echo @@end'
} > "$ARB/flaky.sh"
new_disk "$ARB/flaky.img"
run_case flaky "blkdebug:$ARB/flaky.conf:$ARB/flaky.img" "$ARB/flaky.sh"
S="$ARB/flaky.out"
n=$(grep -ac 'fat: read error\|mscrun\|usb.*fail' "$S"); [ "${n:-0}" -ge 1 ] && ok "read errors reached the OS: $n lines" || bad "no read error seen (blkdebug not active?)"
num "no wrong osum.mb/root.img/wlan.cnf sha" $(( $(sha_wrong "$S" "$SHA_K" osum.mb) + $(sha_wrong "$S" "$SHA_R" root.img) + $(sha_wrong "$S" "$SHA_W" wlan.cnf) )) 0
num "after the errors: osum.mb sha equal, rounds" "$(sha_count "$S" "$SHA_K" osum.mb)" $((ROUNDS - 1))
num "after the errors: root.img sha equal, rounds" "$(sha_count "$S" "$SHA_R" root.img)" $((ROUNDS - 1))
num "after the errors: wlan.cnf sha equal, rounds" "$(sha_count "$S" "$SHA_W" wlan.cnf)" $((ROUNDS - 1))
n=$(grep -ac '^small file 5$' "$S"); [ "${n:-0}" -ge $((6 * (ROUNDS - 1))) ] && ok "after the errors: small/s05.txt opens ($n lines)" || bad "small/s05.txt: $n lines, expected >= $((6 * (ROUNDS - 1)))"
summary_emit "$pass" "$fail" 0
