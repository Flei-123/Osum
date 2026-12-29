#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate: a system beside "Windows" is installed encrypted, moves into a bigger gap without data loss
# (power cuts included), grows its file system again, and opens at the boot prompt.
#   1. host oracle of lib/disks/rootgrow (+ a mutant of the table switch that must go red)
#   2. QEMU: dualcli --crypt on a Windows-like GPT, move with two power cuts, re-extension, prompt
# ORACLE_ONLY=1 stops after part 1. DISK_MIB / WIN_MIB size the disk.   Run: /root/jarvis/bin/heavy bash tools/rootmove/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
. tools/lib/qemu.sh
. tools/rootmove/guest.sh
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { if grep -aqE -- "$2" "$1"; then ok "$3"; else bad "$3"; grep -aE 'expand:|grow:|rootmove:|crypt:|install:|dualcli|error|panic' "$1" | tail -8; fi; }
same() { if [ -n "$1" ] && [ "$1" = "$2" ]; then ok "$3"; else bad "$3 ($1 / $2)"; fi; }
T=$(mktemp -d)
QPID=""
trap '[ -n "$QPID" ] && kill -9 $QPID 2>/dev/null; rm -rf "$T"' EXIT

echo "== 1. host oracle: plan, switch with power cuts, cleanup =="
oracle() {
    FIRNLIB=$1 "$FIRNC" --profile=app tools/rootmove/oracle.fi -o "$T/oracle" > "$T/oracle.build" 2>&1 || return 2
    "$T/oracle" > "$T/oracle.txt" 2>&1
}
if oracle "$PWD/lib"; then
    ok "$(grep -c '^OK' "$T/oracle.txt") oracle checks"
else
    bad "oracle"; head -8 "$T/oracle.build"; grep -a FAIL "$T/oracle.txt"
fi
cp -r lib "$T/mutant"
# Two commits instead of one: a cut between them leaves two committed roots.
sed -i 's/if !retype_entry(arr, nent, a, kind_a) || !retype_entry(arr, nent, b, kind_b) {/if !retype_entry(arr, nent, a, kind_a) || commit(write, scratch) != E_OK || !retype_entry(arr, nent, b, kind_b) {/' "$T/mutant/disks/gptw.fi"
grep -q 'commit(write, scratch) != E_OK || !retype_entry' "$T/mutant/disks/gptw.fi" || bad "negative control: mutant not applied"
if oracle "$T/mutant"; then
    bad "negative control stays green"
elif grep -aq '^FAIL switch: every cut' "$T/oracle.txt"; then
    ok "negative control: a two-step switch turns it red"
else
    bad "negative control red for another reason"
fi
if [ -n "${ORACLE_ONLY:-}" ]; then echo "ROOTMOVE: $pass passed, $fail failed"; [ $fail = 0 ]; exit; fi

echo "== 2. build =="
build_image() {
    PROGS="sh ls cat echo rm mkdir df sync fsck ota growfill diskctl dualcli" APPS=" " \
        bash tools/install/build.sh "$1" > "$T/build.log" 2>&1
}
# BUILD_DIR=<dir> keeps and reuses the image (debugging)
if [ -n "${BUILD_DIR:-}" ] && [ -f "$BUILD_DIR/quelle.crc" ]; then
    ln -s "$BUILD_DIR" "$T/build"
else
    mkdir -p "${BUILD_DIR:-$T/build}"
    [ -z "${BUILD_DIR:-}" ] || ln -s "$BUILD_DIR" "$T/build"
    build_image "$T/build" || { bad "build"; tail -20 "$T/build.log"; exit 1; }
fi
ok "image ready"

DISK="$T/disk.img"
PW=zyx-geheim9
MIB=2048
SHRUNK_MIB=500
# Windows' size before it "shrinks"; DISK_MIB=112640 WIN_MIB=106496 ends with a root above 100 GiB (sparse).
DISK_MIB=${DISK_MIB:-4096}
WIN_MIB=${WIN_MIB:-3300}
WIN_GUID=11111111-2222-3333-4444-555555555555
# sparse files, 100 MiB boot partition
dd if=/dev/null of="$DISK" bs=1M seek="$DISK_MIB" status=none
sgdisk -o "$DISK" > /dev/null
sgdisk -n 1:2048:+100M -t 1:EF00 -n 2:0:+${WIN_MIB}M -t 2:0700 -u 2:$WIN_GUID -n 3:0:+50M -t 3:2700 "$DISK" > /dev/null
dd if=/dev/null of="$T/esp.img" bs=1M seek=100 status=none
mkfs.vfat -F 32 "$T/esp.img" > /dev/null
dd if="$T/esp.img" of="$DISK" bs=1M seek=1 conv=notrunc status=none
part() { python3 -I tools/rootmove/disk.py "$DISK" table | awk -v n="$1" -v f="$2" '$1==n {print $f}'; }
sum() { python3 -I tools/rootmove/disk.py "$DISK" sum "$@"; }
WIN_START=$(part 2 2)
REC_START=$(part 3 2); REC_SECT=$(part 3 3)
for at in 0 200 $((SHRUNK_MIB - 4)); do
    dd if=/dev/urandom of="$DISK" bs=1M seek=$((WIN_START / MIB + at)) count=4 conv=notrunc status=none
done
dd if=/dev/urandom of="$DISK" bs=1M seek=$((REC_START / MIB)) count=8 conv=notrunc status=none
WIN_SUM=$(sum "$WIN_START" $((SHRUNK_MIB * MIB)))
REC_SUM=$(sum "$REC_START" "$REC_SECT")

[ -z "${BUILD_ONLY:-}" ] || exit 0
echo "== 3. install beside, encrypted =="
CRC=$(cat "$T/build/quelle.crc")
BOOT_LIMIT=900 boot inst "modfs modcrc=$CRC script=dualcli /dev/sda --yes --name sda --crypt $PW;sync" \
    -initrd "$T/build/quelle.img"
finish_guest
has "$T/inst.txt" 'install: recovery key = [0-9]{5}(-[0-9]{5}){7}' "the recovery key is shown"
KEY=$(grep -aoE 'recovery key = [0-9-]+' "$T/inst.txt" | head -1 | awk '{print $4}')
same "$(python3 -I tools/rootmove/disk.py "$DISK" header)" "magic slots 2 layout 0" "encrypted root with two key slots"
same "$(sum "$REC_START" "$REC_SECT")" "$REC_SUM" "install: recovery partition unchanged"
ROOT_SECT=$(part 4 3)

echo "== 4. first start: fill the system, then Windows gets smaller =="
boot first "kryptopw=$PW script=ota system grow;mkdir /m;growfill many /m 400;growfill manycheck /m 400;diskctl expand status;sync"
finish_guest
has "$T/first.txt" 'growfill: bad = 0' "files written"
has "$T/first.txt" 'expand: state no-room' "no offer while Windows fills the disk"
has "$T/first.txt" 'grow: done' "file system covers its partition"
sgdisk -d 2 -n 2:"$WIN_START":+${SHRUNK_MIB}M -t 2:0700 -u 2:$WIN_GUID "$DISK" > /dev/null
boot plan "kryptopw=$PW script=diskctl expand status;diskctl expand start;sync"
finish_guest
has "$T/plan.txt" 'expand: state can' "the gap in front of recovery is offered"
has "$T/plan.txt" 'expand: state pending' "the move is scheduled"
ESP_SUM=$(sum 2048 204800)

echo "== 5. power cuts during the move =="
for cut in 'copying percent=40' 'verifying percent=50'; do
    boot cut "kryptopw=$PW script=sync"
    if wait_line cut "rootmove: $cut"; then ok "reached '$cut'"; else bad "no '$cut'"; grep -aE 'rootmove:|crypt:|panic|part:' "$T/cut.txt" | tail -12; tail -3 "$T/cut.txt"; fi
    power_off
    same "$(part 4 4)" ofs "after the cut the old root is still the root"
done

echo "== 6. the move completes =="
boot moved "kryptopw=$PW script=ota system grow;diskctl expand status;growfill manycheck /m 400;mkdir /n;growfill many /n 100;ls /n;df;sync"
finish_guest
has "$T/moved.txt" 'rootmove: the system now lives at' "switched to the new partition"
has "$T/moved.txt" 'expand: old system partition freed' "old partition freed after the start"
has "$T/moved.txt" 'grow: done' "file system grown a second time"
has "$T/moved.txt" 'growfill: bad = 0' "every file is the same after the move"
NEW_SECT=$(python3 -I tools/rootmove/disk.py "$DISK" table | awk '$4=="ofs" {print $3}')
if [ "${NEW_SECT:-0}" -gt $((ROOT_SECT * 3)) ]; then ok "root partition grew: $ROOT_SECT -> $NEW_SECT sectors"; else bad "root did not grow ($ROOT_SECT -> $NEW_SECT)"; fi
same "$(python3 -I tools/rootmove/disk.py "$DISK" table | grep -c ' old$')" 0 "no leftover partition"
same "$(sum "$WIN_START" $((SHRUNK_MIB * MIB)))" "$WIN_SUM" "Windows partition unchanged"
same "$(sum "$REC_START" "$REC_SECT")" "$REC_SUM" "recovery partition unchanged"
same "$(sum 2048 204800)" "$ESP_SUM" "boot partition unchanged by the move"
boot again "kryptopw=$PW script=fsck;growfill manycheck /m 400;sync"
finish_guest
has "$T/again.txt" 'growfill: bad = 0' "files survive another start"
if grep -aq '^fsck: fixed' "$T/again.txt"; then bad "fsck had to repair"; else ok "fsck repairs nothing"; fi

echo "== 7. the boot prompt: wrong passphrase, recovery key, German layout, USB keyboard =="
boot rec ""
# longer than the hang watch allows a busy kernel (soft limit 20 s): waiting for the user is not a hang
wait_line rec 'crypt: passphrase:' && sleep 25 && type_keys rec $(keys_of wrongpass us) ret
if wait_line rec 'crypt: wrong passphrase' 60; then ok "a wrong passphrase is refused"; else bad "wrong passphrase"; fi
type_keys rec $(keys_of "$KEY" us) ret
if wait_line rec 'crypt: unlocked slot=1' 90; then ok "the recovery key opens (slot 1, with '-')"; else bad "recovery key"; tail -5 "$T/rec.txt"; fi
if grep -aq 'hang: cpu' "$T/rec.txt"; then bad "the hang watch reports the waiting prompt"; else ok "no hang report while the prompt waits"; fi
if grep -aq 'key: ' "$T/rec.txt"; then bad "typed secrets appear in the log"; else ok "typed secrets stay out of the log"; fi
power_off
python3 -I tools/rootmove/disk.py "$DISK" set-layout 1
boot de ""
wait_line de 'crypt: passphrase:' && type_keys de $(keys_of "$PW" de) ret
if wait_line de 'crypt: unlocked slot=0' 90; then ok "German layout: z and y as printed on the keys"; else bad "German layout"; tail -5 "$T/de.txt"; fi
power_off
# "usb" starts the USB stack, as the installed boot entry does
boot usb usb -machine pc,i8042=off -device qemu-xhci -device usb-kbd
wait_line usb 'crypt: passphrase:' && type_keys usb $(keys_of "$PW" de) ret
if wait_line usb 'crypt: unlocked slot=0' 90; then ok "a USB keyboard answers the prompt"; else bad "USB keyboard"; tail -5 "$T/usb.txt"; fi
power_off

echo "ROOTMOVE: $pass passed, $fail failed"
[ $fail = 0 ]
