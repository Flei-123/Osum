#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/autobackup/run.sh -- r146: the service backs up to a drive, a blank disk is restored from it, and the
# failures (cut run, full drive, missing drive, damaged backup) leave older backups intact.
#
#   heavy bash tools/autobackup/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
. tools/lib/firnenv.sh
OUT=${OUT:-$(mktemp -d)}
mkdir -p "$OUT"
export OUT
trap '[ -n "${KEEP:-}" ] || rm -rf "$OUT"' EXIT

pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' is not in $(basename "$1")"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is in $(basename "$1")" || ok "$3"; }
same() { if [ "$2" = "$3" ]; then ok "$1: $2"; else bad "$1: '$2', expected '$3'"; fi; }
sum() { sha256sum < "$1" | cut -d' ' -f1; }

# name, script, [time limit]; the second disk is the backup drive (mounted at /mnt). It is a fixed disk in QEMU,
# so the write lock for disks that are not the system disk has to be off.
boot() {
    OUT="$OUT" ZWEITE_PLATTE="${DRIVE-$OUT/drive.img}" OSUM_EXTRA=nowlock OSUM_RTC="base=2026-12-29T12:00:00,clock=vm" \
        bash tools/install/oneshot.sh "$1" "${WIE:-iso}" "$2;exit" "${3:-900}" > /dev/null 2>&1
    sed -i -e 's/\x1b\[[0-9;=]*[a-zA-Z]//g' "$OUT/$1.txt" 2>/dev/null
    cat "$OUT/$1.rc" 2>/dev/null
}
hash_of() { grep -aoE "^[0-9a-f]{64}  $2\$" "$1" | tail -1 | cut -c1-64; }
on_drive() { mtype -i "$OUT/drive.img@@1048576" "::$1"; }

new_drive() {
    head -c $(($1 * 1024 * 1024)) /dev/zero > "$OUT/fat.img"
    mkfs.vfat -F 32 -s 1 -n OSUMSTORE "$OUT/fat.img" > /dev/null 2>&1 || bad "mkfs.vfat"
    head -c $((($1 + 16) * 1024 * 1024)) /dev/zero > "$OUT/drive.img"
    printf 'label: dos\nstart=2048, type=c\n' | sfdisk "$OUT/drive.img" > /dev/null 2>&1 || bad "sfdisk"
    dd if="$OUT/fat.img" of="$OUT/drive.img" bs=512 seek=2048 conv=notrunc status=none
    rm -f "$OUT/fat.img"
}

STORE=/mnt/stick/OrientOS-Backup
USERFILES="/users/tester/notes.txt /users/tester/docs/deep.txt /users/tester/tool.bin"
DATA="mkdir /users;mkdir /users/tester;mkdir /users/tester/docs;mkdir /users/tester/.ssh;echo note-marker-7 > /users/tester/notes.txt;echo deep-file-9 > /users/tester/docs/deep.txt;cp /bin/sh /users/tester/tool.bin;echo PRIVATE-KEY-PLAINTEXT > /users/tester/.ssh/id_ed25519"
SETUP="mount;mkdir /mnt/stick;backupd setup usb /mnt/stick"

echo "== 1. rules on the host, build =="
"$FIRNC" --test tools/autobackup/host.fi > "$OUT/host.log" 2>&1 && ok "backup rules (host test)" || { bad "host test"; tail -20 "$OUT/host.log"; }
# smbrun is the only way to smbctl: it owns the one-shot password file that -F deletes.
same "programs starting smbctl" "$(grep -rlaF '/bin/smbctl\0' kernel --include='*.fi' | xargs)" "kernel/user/smbrun.fi"
PROGS="sh ls cat echo cp mv rm mkdir rmdir touch head tail wc grep true false sleep ps kill uname date df mount umount install opk sync find chmod id whoami backup backupd recover shasum" \
    bash tools/install/build.sh "$OUT" > "$OUT/build.log" 2>&1 || { bad "build.sh"; tail -20 "$OUT/build.log"; exit 1; }
[ -f "$OUT/bin/backupd" ] && ok "backupd is built" || { bad "backupd is not built"; exit 1; }
head -c $((256 * 1024 * 1024)) /dev/zero > "$OUT/ziel.img"

echo "== 2. the service backs up onto the drive =="
new_drive 96
rc=$(boot save "$DATA;shasum $USERFILES;$SETUP;backupd tick;cat /etc/backup.state;backupd tick;echo changed-later >> /users/tester/notes.txt;sleep 2;backupd run;cat /etc/backup.state;shasum $USERFILES;backup list $STORE")
same "save run: exit code" "$rc" "21"
has "$OUT/save.txt" "result=0" "the pass reports success"
NAMES=$(grep -aoE '\bauto-[0-9]+' "$OUT/save.txt" | sort -u)
same "passes after tick, tick and run (the second tick is the same day)" "$(grep -ac '^new chunks: ' "$OUT/save.txt")" "2"
has "$OUT/save.txt" "dropped snaps: 1" "of two backups on one day the older is thinned"
same "snapshots listed" "$(echo "$NAMES" | wc -w)" "1"
LATEST=$(echo "$NAMES" | tail -1)
on_drive /stick/OrientOS-Backup/PACK > "$OUT/PACK.bin" 2>/dev/null
[ -s "$OUT/PACK.bin" ] && ok "the pack is on the drive" || bad "no pack on the drive"
grep -qaF PRIVATE-KEY-PLAINTEXT "$OUT/PACK.bin" && bad "the SSH key is on the drive in clear" || ok "no SSH key on the drive"
declare -A WANT
for f in $USERFILES; do WANT[$f]=$(hash_of "$OUT/save.txt" "$f"); [ ${#WANT[$f]} -eq 64 ] && ok "reference hash of $f" || bad "no reference hash of $f"; done
cp "$OUT/drive.img" "$OUT/drive-good.img"

echo "== 3. a cut run (stray octets and half an index line) does not poison the next one =="
{ cat "$OUT/PACK.bin"; head -c 5000 /dev/urandom; } > "$OUT/PACK.torn"
on_drive /stick/OrientOS-Backup/INDEX > "$OUT/INDEX.torn"
printf 'deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef\t12\t4' >> "$OUT/INDEX.torn"
mcopy -o -i "$OUT/drive.img@@1048576" "$OUT/PACK.torn" ::/stick/OrientOS-Backup/PACK
mcopy -o -i "$OUT/drive.img@@1048576" "$OUT/INDEX.torn" ::/stick/OrientOS-Backup/INDEX
rc=$(boot torn "$DATA;echo written-after-the-cut > /users/tester/new.txt;$SETUP;backupd run;cat /etc/backup.state;backup list $STORE;backup verify $STORE $LATEST")
has "$OUT/torn.txt" "result=0" "the next pass succeeds"
NEWEST=$(grep -aoE '\bauto-[0-9]+' "$OUT/torn.txt" | sort | tail -1)
rc=$(boot torn2 "mount;backup verify $STORE $NEWEST")
for f in torn torn2; do
    has "$OUT/$f.txt" "corrupt: 0" "$f: no corrupt block"
    has "$OUT/$f.txt" "missing: 0" "$f: no missing block"
done

echo "== 4. drive gone: reported, older backups untouched =="
rc=$(boot gone "$DATA;$SETUP;mv $STORE/TARGET /mnt/target.away;backupd run;cat /etc/backup.state;mv /mnt/target.away $STORE/TARGET;backup verify $STORE $NEWEST")
has "$OUT/gone.txt" "result=1" "missing target is reported"
has "$OUT/gone.txt" "corrupt: 0" "the old snapshot still verifies"

echo "== 5. retention: 10 days keep 8 =="
cmds="mount;mkdir /r;echo x > /r/a"
day=0
while [ $day -lt 10 ]; do cmds="$cmds;backup save /r /mnt/ret auto-$((1798545600 - day * 86400))"; day=$((day + 1)); done
rc=$(boot ret "$cmds;backup prune /mnt/ret;backup list /mnt/ret")
has "$OUT/ret.txt" "dropped snaps: 2" "exactly the two days outside 7 daily / 4 weekly are dropped"

echo "== 6. a full drive is reported and older backups stay readable =="
cp "$OUT/drive-good.img" "$OUT/drive.img"
FREE=$(mdir -i "$OUT/drive.img@@1048576" ::/ | grep -a 'bytes free' | tr -dc '0-9')
head -c $((FREE - 128 * 1024)) /dev/zero > "$OUT/filler"
mcopy -i "$OUT/drive.img@@1048576" "$OUT/filler" ::/filler && ok "drive filled up to about 128 KiB" || bad "cannot fill the drive"
rm -f "$OUT/filler"
# the four programs copied below are several hundred KiB of new blocks
rc=$(boot full "$DATA;cp /bin/backup /users/tester/b1;cp /bin/backupd /users/tester/b2;cp /bin/install /users/tester/b3;cp /bin/find /users/tester/b4;$SETUP;backupd run;cat /etc/backup.state;backup verify $STORE $LATEST")
has "$OUT/full.txt" "result=3" "full target is reported"
has "$OUT/full.txt" "corrupt: 0" "the older snapshot still verifies"
has "$OUT/full.txt" "missing: 0" "nothing of it is missing"

echo "== 7. a damaged backup never touches the blank disk =="
cp "$OUT/drive-good.img" "$OUT/drive.img"
python3 -I - "$OUT/PACK.bin" <<'PY'
import sys
b = bytearray(open(sys.argv[1], 'rb').read())
b[len(b) // 2] ^= 1
open(sys.argv[1] + '.bad', 'wb').write(b)
PY
mcopy -o -i "$OUT/drive.img@@1048576" "$OUT/PACK.bin.bad" ::/stick/OrientOS-Backup/PACK
head -c $((256 * 1024 * 1024)) /dev/zero > "$OUT/ziel.img"
BEFORE=$(sum "$OUT/ziel.img")
rc=$(boot damaged "mount;recover /dev/hda $STORE $LATEST --yes --into /users")
has "$OUT/damaged.txt" "recover: backup verify failed, target untouched" "damaged backup refused"
same "blank disk after the refused run" "$(sum "$OUT/ziel.img")" "$BEFORE"

echo "== 8. restore onto the blank disk, boot it, compare the user files =="
cp "$OUT/drive-good.img" "$OUT/drive.img"
rc=$(boot recover "mount;recover /dev/hda $STORE $LATEST --yes --into /users" 1500)
has "$OUT/recover.txt" "recover: done" "system installed from the drive's backup"
rc=$(WIE=platte boot restored "mount;mkdir /users;backup restore $STORE $LATEST /users;shasum $USERFILES;ls /users/tester/.ssh" 900)
same "boot from the restored disk: exit code" "$rc" "21"
for f in $USERFILES; do same "checksum of $f" "$(hash_of "$OUT/restored.txt" "$f")" "${WANT[$f]}"; done

echo "=================================================================="
echo "$pass green, $fail red"
[ "$fail" -eq 0 ] || exit 1
