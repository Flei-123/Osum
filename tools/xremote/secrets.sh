#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate: secrets on the action bus (kernel/user/secretgate.fi). One QEMU guest with the broker,
# settingsd and xremoted (no host package needed): the person, the Settings bundle and X-Remote
# read the remote password; another app, Jarvis and another account get nothing.
set -uo pipefail
cd "$(dirname "$0")/../.."

pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
finish() { echo "XRSECRETS: $pass passed, $fail failed"; [ "$fail" = 0 ]; exit; }

echo "== 1. every secret-looking setting is registered =="
for key in $(awk '$1 == "setting" && $2 ~ /(passw|secret|token|psk|fixedpw)/ { print $2 }' etc/settings.schema); do
    if grep -qF "\"$key\\0\"" kernel/user/secretgate.fi; then ok "$key is in secretgate.fi"
    else bad "$key is a secret setting and is not in secretgate.fi"; fi
done

TMPD=$(mktemp -d)
[ -n "${XRSECRETS_KEEP:-}" ] || trap 'rm -rf "$TMPD"' EXIT
PROGS="sh cat echo sleep mkdir cp chmod rm su orientbus act settingsd xremoted"
ACCEL=tcg
[ -e /dev/kvm ] && ACCEL=kvm

echo "== 2. build =="
. tools/lib/firnenv.sh
mkdir -p "$TMPD/bin"
bash tools/sync/build.sh "$TMPD/bin" 0 $PROGS > "$TMPD/b.txt" 2>&1 \
    || { bad "the programs do not build"; head -20 "$TMPD/b.txt"; finish; }
./tools/build-kernel.sh "$TMPD/k0.img" --stufe 0 > "$TMPD/k.txt" 2>&1 \
    || { bad "the kernel does not build"; tail -5 "$TMPD/k.txt"; finish; }

printf 'root:x:0:0:root:/:/bin/sh\nmara:x:1001:1001:Mara:/:/bin/sh\n' > "$TMPD/passwd"
printf 'root:x:0:\nmara:x:1001:\n' > "$TMPD/group"
: > "$TMPD/system"

A=(build "$TMPD/disk.img" 20000 /lib/
    "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf"
    /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /run/ /var/ /var/log/ /etc/ /etc/actions.d/ /etc/orientbus/
    /apps/ /apps/xremote.osp/ /apps/xremote.osp/bin/ /apps/spy.osp/ /apps/spy.osp/bin/
    /apps/settings.osp/ /apps/settings.osp/bin/)
for p in $PROGS; do A+=("/bin/$p=$TMPD/bin/$p.elf"); done
A+=("/apps/xremote.osp/ACTIONS=pakete/xremote/ACTIONS"
    "/apps/xremote.osp/bin/act=$TMPD/bin/act.elf"
    "/apps/spy.osp/bin/act=$TMPD/bin/act.elf"
    "/apps/settings.osp/bin/act=$TMPD/bin/act.elf"
    "/apps/settings.osp/SYSTEM=$TMPD/system"
    "/etc/settings.schema=etc/settings.schema"
    "/etc/actions.d/settings.actions=etc/actions.d/settings.actions"
    "/etc/passwd=$TMPD/passwd" "/etc/group=$TMPD/group"
    "/t/s.sh=tools/xremote/secrets-guest.sh")
bash tools/mkfsfi/mkfs.sh "${A[@]}" > "$TMPD/mkfs.txt" 2>&1 || { bad "mkfs failed"; tail -3 "$TMPD/mkfs.txt"; finish; }

echo "== 3. guest =="
timeout 180 qemu-system-x86_64 -accel "$ACCEL" -kernel "$TMPD/k0.img" -m 512 \
    -append "osum vfs nokbd bus script=sh /t/s.sh;exit" \
    -serial "file:$TMPD/ser.txt" -display none -no-reboot \
    -drive "file=$TMPD/disk.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
tr -cd '\11\12\15\40-\176' < "$TMPD/ser.txt" > "$TMPD/ser.clean"

# the text between two markers of the guest script
part() { awk -v a="==$1==" -v b="==$2==" 'index($0,a){f=1;next} index($0,b){f=0} f' "$TMPD/ser.clean"; }
sees()   { part "$1" "$2" | grep -aF -- "$3" > /dev/null && ok "$4" || bad "$4 -- '$3' missing"; }
blind()  { part "$1" "$2" | grep -aF -- "$3" > /dev/null && bad "$4 -- '$3' leaked" || ok "$4"; }
# a blind check alone also passes when the call never ran
answers() { sees "$1" "$2" "$3" "$4"; }

FIXED=Fix3dSecretAA
RUN=RunSecret4242
sees PERSON SETTINGS "password=$RUN" "the person reads the password (xremote.status)"
sees PERSON SETTINGS "value=$RUN" "the person reads remote.password (settings.get)"
sees SETTINGS XREMOTE "password=$RUN" "the Settings bundle reads the password"
sees SETTINGS XREMOTE "value=$RUN" "the Settings bundle reads remote.password"
sees XREMOTE SPY "client=app:xremote" "the X-Remote program is labelled app:xremote"
sees XREMOTE SPY "password=$RUN" "X-Remote reads the password (xremote.status)"
sees XREMOTE SPY "value=$RUN" "X-Remote reads remote.password"
sees SPY JARVIS "client=app:spy" "the foreign program is labelled app:spy"
answers SPY JARVIS "enabled=" "a foreign app still gets the state"
answers SPY JARVIS "remote.password=" "a foreign app still gets the list"
answers SPY JARVIS "change." "a foreign app still gets the history"
for secret in "$FIXED" "$RUN"; do
    blind SPY JARVIS "$secret" "a foreign app never sees $secret (status, get, list, dry run, history)"
    blind JARVIS MARA "$secret" "Jarvis never sees $secret"
    blind MARA EVENTS "$secret" "another account never sees $secret"
    blind EVENTS JOURNAL "$secret" "the settings.changed event does not carry $secret"
    blind JOURNAL END "$secret" "the journal does not hold $secret"
done
answers JARVIS MARA "enabled=" "Jarvis still gets the state"
answers MARA EVENTS "enabled=" "another account still gets the state"
answers EVENTS JOURNAL "key=remote.password" "the foreign listener did hear the change"
answers JOURNAL END "key=remote.fixedpw" "the journal recorded the change"
finish
