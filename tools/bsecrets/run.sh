#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Attack gate: somebody who finds the backup stick greps it for credentials.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
export FIRNLIB="$(pwd)/lib"
. tools/lib/firnenv.sh
BLOCKS=32768

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
finish() { echo "BSECRETS: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit; }

command -v qemu-system-x86_64 >/dev/null 2>&1 || { echo "bsecrets: skipped, qemu-system-x86_64 missing"; exit 0; }

# Every credential file of the system: <path below the backed up root>|<marker>
SECRETS="etc/wlan.conf|MARK-wlan-passphrase
etc/wlan.profiles|MARK-saved-network
etc/wlan.eap|MARK-school-login
esp/wlan.cnf|MARK-esp-copy
etc/xremote.secret|MARK-remote-password
etc/shadow|MARK-password-hash
etc/shadow.alt|MARK-previous-hash
etc/ssh/ssh_host_ed25519_key|MARK-host-key
users/ada/.ssh/id_ed25519|MARK-user-ssh-key
etc/odb.token|MARK-debug-token
etc/dbgsrv.token|MARK-server-token"
# Machine identity never travels, not even sealed.
NEVER="etc/jarvis/device.key|MARK-device-key
etc/pin|MARK-pin-hash
etc/social/local.token|MARK-session-token
var/xremote/.config/freeviewer/identity.txt|MARK-remote-identity"
PLAIN="users/ada/notes.txt|MARK-ordinary-note"

echo "== 1. build =="
PROGS="sh ls cat echo backup"
if [ -n "${KERNEL:-}" ]; then cp "$KERNEL" "$TMPD/k0.img"; else bash tools/build-kernel.sh "$TMPD/k0.img" --stufe 0 > "$TMPD/b0.txt" 2>&1; fi
[ -s "$TMPD/k0.img" ] && ok "kernel builds" || { bad "kernel build failed"; tail -5 "$TMPD/b0.txt"; finish; }
bash tools/vault/build.sh "$TMPD/bin" 0 $PROGS > "$TMPD/bprog.txt" 2>&1 \
    && ok "programs build" || { bad "program build failed"; head -10 "$TMPD/bprog.txt"; finish; }

echo "== 2. image =="
declare -A DIRS=()
FILES=()
i=0
while IFS='|' read -r path marker; do
    i=$((i+1))
    printf '%s\n' "$marker" > "$TMPD/f$i"
    FILES+=("/d/$path=$TMPD/f$i")
    dir="/d/$path"
    while dir=${dir%/*}; [ -n "$dir" ]; do DIRS["$dir/"]=1; done
done <<< "$SECRETS
$NEVER
$PLAIN"
cat > "$TMPD/t_run.sh" <<'EOS'
echo ==WHOLE==
backup save /d /plain s1
echo ==SUB==
backup save /d/etc /sub s1
echo ==SEALED==
backup save /d /sealed s1 -mMasterPw1
echo ==RESTORE==
backup restore /sealed s1 /out -mMasterPw1
echo ==END==
EOS
mapfile -t DIRLIST < <(printf '%s\n' "${!DIRS[@]}" | LC_ALL=C sort)
bash tools/mkfsfi/mkfs.sh build "$TMPD/disk.img" $BLOCKS /bin/ /t/ /plain/ /sub/ /sealed/ /out/ /proc/ /dev/ "${DIRLIST[@]}" \
    /bin/sh="$TMPD/bin/sh.elf" /bin/cat="$TMPD/bin/cat.elf" /bin/echo="$TMPD/bin/echo.elf" \
    /bin/ls="$TMPD/bin/ls.elf" /bin/backup="$TMPD/bin/backup.elf" \
    "${FILES[@]}" /t/run.sh="$TMPD/t_run.sh" > "$TMPD/mkfs.txt" 2>&1 \
    && ok "image holds the credential files" || { bad "mkfs failed"; tail -3 "$TMPD/mkfs.txt"; finish; }

echo "== 3. back up in the guest =="
timeout 900 $QEMU_X86 -kernel "$TMPD/k0.img" -m 256 \
    -append "osum vfs nokbd script=sh /t/run.sh;exit" -serial "file:$TMPD/run.txt" -display none \
    -no-reboot -drive "file=$TMPD/disk.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
grep -aq '==END==' "$TMPD/run.txt" && ok "guest ran all backups" || { bad "guest did not finish"; tail -15 "$TMPD/run.txt"; finish; }

guest_file() { bash tools/mkfsfi/mkfs.sh cat "$TMPD/disk.img" "$1" 2>/dev/null; }
for store in plain sub sealed; do guest_file "/$store/PACK" > "$TMPD/$store.pack"; done

echo "== 4. the attacker reads the stick =="
[ -s "$TMPD/plain.pack" ] && grep -aq MARK-ordinary-note "$TMPD/plain.pack" \
    && ok "COUNTER-PROOF: an ordinary file is readable in the pack" || bad "COUNTER-PROOF: ordinary file not found, the search proves nothing"
for store in plain sub sealed; do
    [ -s "$TMPD/$store.pack" ] || [ "$store" = sub ] || bad "$store: empty pack"
    leaked=$(grep -ao 'MARK-[a-z-]*' "$TMPD/$store.pack" | grep -v ordinary-note | sort -u | tr '\n' ' ')
    [ -z "$leaked" ] && ok "$store: no credential in clear text" || bad "$store: readable credentials: $leaked"
done

echo "== 5. the owner restores with the master password =="
while IFS='|' read -r path marker; do
    [ "$(guest_file "/out/$path" | tr -d '\n')" = "$marker" ] && ok "restored $path" || bad "not restored: $path"
done <<< "$SECRETS"
while IFS='|' read -r path marker; do
    guest_file "/out/$path" | grep -aqF "$marker" && bad "machine identity travelled: $path" || ok "never travels: $path"
done <<< "$NEVER"
finish
