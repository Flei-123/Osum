#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/autobackup/smb.sh -- r146: the backup service against a real Samba server: publish, a second machine
# without a spool, a cut-off index upload, an unreachable server, and getting files back.
#
#   heavy bash tools/autobackup/smb.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)

NIC=${HWNET_NIC:-e1000}
NS=bks-$$
V0=bk0-$$
V1=bk1
QPORT=$(( 15000 + ($$ % 400) * 2 ))
BPORT=$(( QPORT + 1 ))
TMPD=$(mktemp -d)
chmod 755 "$TMPD"
BRPID=""
. tools/smb/samba.sh
. tools/smb/guestnet.sh
cleanup() { wire_down; [ -n "${KEEP:-}" ] && { mkdir -p "$KEEP"; cp "$TMPD"/*.txt "$TMPD"/*.log "$KEEP"/; ls -l "$SHARE" > "$KEEP/share.ls"; }; rm -rf "$TMPD"; }
trap cleanup EXIT

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' is missing"; }

export PATH="$PATH:/usr/sbin"
for t in qemu-system-x86_64 ip smbd smbpasswd gcc; do
    command -v "$t" >/dev/null 2>&1 || { echo "AUTOBACKUP-SMB: skipped, $t is missing"; exit 0; }
done

echo "== 1. build =="
. tools/lib/firnenv.sh
PROGS="sh ls cat echo mkdir cp sleep backup backupd" APPS=smbctl \
    bash tools/install/build.sh "$TMPD/progs" > "$TMPD/build.log" 2>&1 || { bad "build.sh"; tail -20 "$TMPD/build.log"; exit 1; }
bash tools/hwnet/build.sh "$TMPD/s0" 0 > "$TMPD/kernel.log" 2>&1 || { bad "the kernel does not build"; exit 1; }
K="$TMPD/s0/k.mb"
gcc -O2 -o "$TMPD/bridge" tools/net/bridge.c || bad "bridge.c"
: > "$TMPD/keep"
files=()
for p in sh ls cat echo mkdir cp sleep backup backupd smbctl; do files+=("/bin/$p=$TMPD/progs/bin/$p"); done
bash tools/mkfsfi/mkfs.sh build "$TMPD/disk.raw" 65536 /bin/ /etc/ /run/ /tmp/ "${files[@]}" /etc/keep="$TMPD/keep" \
    /run/keep="$TMPD/keep" /tmp/keep="$TMPD/keep" > "$TMPD/mkfs.log" 2>&1 && ok "guest image" || { bad "mkfs"; tail -5 "$TMPD/mkfs.log"; exit 1; }
samba_setup "$TMPD/smb" 445
SHARE="$TMPD/smb/share"
SMB_PREFIX="ip netns exec $NS"
SMB_BIND=10.9.0.1
samba_conf auto
samba_user

guest() { # name, script
    wire_up
    samba_conf auto; samba_user
    [ -n "${SERVER_DOWN:-}" ] || samba_start auto || bad "$1: samba did not start"
    RUN_LIMIT=600 GUEST_MEM=512 run_osum "$2" "$TMPD/$1.txt"
    wire_down
}
SETUP="mkdir /users;mkdir /users/tester;echo share-marker-5 > /users/tester/a.txt;cp /bin/sh /users/tester/tool.bin;echo gatepass > /etc/backup.smb;backupd setup smb 10.9.0.1 data gateuser"
SPOOL=/var/backup/spool

echo "== 2. two backups onto the share =="
# Fixed days: retention keeps one automatic snapshot per day.
GUEST_RTC=2026-12-28T12:00:00
guest first "$SETUP;backupd run;cat /etc/backup.state;sleep 2;echo more >> /users/tester/a.txt;backupd run;cat /etc/backup.state;backup list $SPOOL"
has "$TMPD/first.txt" "result=0" "the pass reports success"
for f in PACK INDEX INDEX.bak INDEX.ok; do [ -s "$SHARE/$f" ] && ok "$f is on the share" || bad "$f is missing on the share"; done
same_count=$(ls "$SHARE" | grep -c '^S-auto-')
[ "$same_count" = 1 ] && ok "one snapshot per day on the share" || bad "$same_count snapshots on the share after one day"
FIRST=$(ls "$SHARE" | grep '^S-auto-' | head -1); FIRST=${FIRST#S-}

echo "== 3. a machine without a spool keeps the older snapshots, and a cut index upload heals =="
head -c 100 "$SHARE/INDEX" > "$TMPD/cut" && cp "$TMPD/cut" "$SHARE/INDEX"
GUEST_RTC=2026-12-29T12:00:00
guest second "$SETUP;echo new > /users/tester/b.txt;backupd run;cat /etc/backup.state;backupd fetch;backup verify $SPOOL $FIRST;backup get $SPOOL $FIRST /tester/a.txt /a.back;cat /a.back"
has "$TMPD/second.txt" "result=0" "the pass succeeds from the spare index"
[ "$(ls "$SHARE" | grep -c '^S-auto-')" = 2 ] && ok "the older day is still on the share" || bad "the older snapshot is gone from the share"
has "$TMPD/second.txt" "corrupt: 0" "the oldest snapshot verifies"
has "$TMPD/second.txt" "missing: 0" "nothing of it is missing"
grep -qa '^share-marker-5' "$TMPD/second.txt" && ok "one file comes back" || bad "the file did not come back"

echo "== 4. server unreachable =="
before=$(cat "$SHARE"/* 2>/dev/null | sha256sum)
SERVER_DOWN=1 guest down "$SETUP;backupd run;cat /etc/backup.state"
has "$TMPD/down.txt" "result=1" "missing target is reported"
[ "$(cat "$SHARE"/* 2>/dev/null | sha256sum)" = "$before" ] && ok "the share is untouched" || bad "the share changed"

echo "AUTOBACKUP-SMB: $pass green, $fail red"
[ "$fail" -eq 0 ] || exit 1
