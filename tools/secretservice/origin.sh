#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `foreignorigin`: the kernel labels every Linux program at exec, so vaultd never takes one for the user.
# One guest without a desktop: a plain static Linux program (guest/probe.c) runs from the native shell, asks vaultd
# directly, starts vaultctl and tries to take over other processes. Native programs stay unlabelled (control).
#   SECRETSERVICE_OUT=<dir>  keep the serial log there
#   Run it through /root/jarvis/bin/heavy.
set -uo pipefail
cd "$(dirname "$0")/../.."
HERE=tools/secretservice
. tools/lib/summary.sh
summary_begin FOREIGNORIGIN
T=$(mktemp -d)
OUT=${SECRETSERVICE_OUT:-$T/out}
trap 'summary_guard; rm -rf "$T"' EXIT
mkdir -p "$OUT" "$T/bin"
pass=0; fail=0
ok() { pass=$((pass + 1)); printf '  OK    %s\n' "$*"; }
bad() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$*"; }
die() { bad "$1"; tail -12 "$2" | sed 's/^/        /'; summary_emit "$pass" "$fail"; exit 1; }
for tool in musl-gcc qemu-system-x86_64; do
    command -v "$tool" > /dev/null || { echo "FOREIGNORIGIN: skipped, $tool is missing"; summary_note skipped; exit 0; }
done
ACCEL=tcg; [ -e /dev/kvm ] && ACCEL=kvm
MAIN_PW=correct-horse-battery
SITE=https://bank.example
LOGIN_NAME=alice-at-bank
LOGIN_HEX=$(printf %s "$LOGIN_NAME" | od -An -tx1 | tr -d ' \n')

. tools/lib/firnenv.sh
PROGS="sh cat echo sleep su vaultd vaultctl"
# shellcheck disable=SC2086
bash tools/sync/build.sh "$T/bin" 0 $PROGS > "$T/build.log" 2>&1 || die "programs build" "$T/build.log"
./tools/build-kernel.sh "$T/kernel" --stufe 0 > "$T/kernel.log" 2>&1 || die "kernel build" "$T/kernel.log"
musl-gcc -static -no-pie -O2 -Wall -o "$T/probe" $HERE/guest/probe.c > "$T/probe.log" 2>&1 || die "probe" "$T/probe.log"
# musl-gcc links the wrong start file for a static PIE, so this one comes from glibc.
gcc -static-pie -fPIE -O2 -Wall -o "$T/probe-pie" $HERE/guest/probe.c > "$T/probe.log" 2>&1 || die "probe-pie" "$T/probe.log"

printf 'root:x:0:0:root:/:/bin/sh\ntester:x:1000:1000:Tester:/:/bin/sh\n' > "$T/passwd"
printf 'root:x:0:\ntester:x:1000:\n' > "$T/group"
printf 'kib=64\npasses=1\nlanes=1\n' > "$T/kdf"
printf '#!/usr/bin/probe origin\n' > "$T/script"
cat > "$T/s.sh" <<EOS
vaultd /secrets 60000 &
sleep -m 500
su tester /bin/vaultctl create pw=$MAIN_PW
su tester /bin/vaultctl put title=Bank origins=$SITE username=$LOGIN_NAME password=s3cr3t-pw-7
echo ==NATIVE==
su tester /bin/vaultctl list
su tester /bin/cat /proc/self/status
echo ==LABELS==
su tester /usr/bin/probe origin
su tester /usr/bin/probe-pie origin
su tester /opt/other/probe origin
su tester /usr/bin/probe-script
su tester /home/link origin
echo ==INHERIT==
su tester /usr/bin/probe run /bin/cat /proc/self/status
echo ==RELABEL==
su tester /usr/bin/probe relabel service:secrets
echo ==DIRECT==
su tester /usr/bin/probe vault 'op=list;'
su tester /usr/bin/probe vault 'op=find;origin=$(printf %s "$SITE" | od -An -tx1 | tr -d ' \n');'
echo ==STATUS==
su tester /usr/bin/probe vault 'op=status;'
echo ==TOOL==
su tester /usr/bin/probe run /bin/vaultctl list
echo ==TAKEOVER==
su tester /bin/sleep 20 &
sleep 1
su tester /usr/bin/probe takeover \$!
echo ==DONE==
EOS

image=("/lib/" "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf" /bin/ /t/ /tmp/ /proc/ /dev/
    /system/ /etc/ /etc/vault/ /secrets/ /var/ /var/log/ /run/ /usr/ /usr/bin/ /opt/ /opt/other/ /home/)
for p in $PROGS; do image+=("/bin/$p=$T/bin/$p.elf"); done
image+=("/etc/passwd=$T/passwd" "/etc/group=$T/group" "/etc/vault/kdf=$T/kdf" "/t/s.sh=$T/s.sh"
    "/usr/bin/probe=$T/probe@755" "/usr/bin/probe-pie=$T/probe-pie@755" "/opt/other/probe=$T/probe@755"
    "/usr/bin/probe-script=$T/script@755" "/home/link->/usr/bin/probe")
bash tools/mkfsfi/mkfs.sh build "$T/disk" 20000 --v3 "${image[@]}" > "$T/mkfs.log" 2>&1 || die "disk image" "$T/mkfs.log"
SER=$OUT/origin.txt
rm -f "$SER"
timeout 240 qemu-system-x86_64 -accel "$ACCEL" -smp 1 -kernel "$T/kernel" -m 512 \
    -append "osum vfs nokbd bus nosched noproc nofs script=sh /t/s.sh;exit" -serial "file:$SER" -display none \
    -no-reboot -drive "file=$T/disk,format=raw,if=ide,index=0" -device isa-debug-exit,iobase=0xf4,iosize=0x04 \
    > "$T/qemu.log" 2>&1
grep -qa '==DONE==' "$SER" || die "the guest script did not finish" "$SER"

part() { sed -n "/==$1==/,/==$2==/p" "$SER" | tr -d '\r'; }
yes() { if part "$1" "$2" | grep -qaE -- "$3"; then ok "$4"; else bad "$4 -- '$3' missing"; part "$1" "$2" | head -12 | sed 's/^/        /'; fi; }
no() { if part "$1" "$2" | grep -qaE -- "$3"; then bad "$4 -- '$3' found"; else ok "$4"; fi; }

yes NATIVE LABELS "$LOGIN_HEX" "control: the user's own vaultctl lists the login"
yes NATIVE LABELS '^Origin: -$' "control: a native program stays unlabelled"
label() { part LABELS INHERIT | grep -a '^PROBE origin=' | sed -n "$1p" | sed 's/.*\[\(.*\)\].*/\1/'; }
one=$(label 1) pie=$(label 2) other=$(label 3) script=$(label 4) link=$(label 5)
[[ $one =~ ^compat:probe\.[0-9a-f]{16}$ ]] && ok "a static Linux program is labelled: $one" || bad "static program label: '$one'"
[[ $pie =~ ^compat:probe-p\.[0-9a-f]{16}$ ]] && ok "a position independent one too: $pie" || bad "pie label: '$pie'"
[ -n "$other" ] && [ "$other" != "$one" ] && ok "the same file name in another folder is another identity" || bad "same-name label: '$other'"
[[ $script == compat:* ]] && [ "$script" != "$one" ] && ok "a script is its own identity, not its interpreter's" || bad "script label: '$script'"
[ -n "$link" ] && [ "$link" = "$one" ] && ok "a link leads to the identity of its target" || bad "link label: '$link' instead of '$one'"
yes INHERIT RELABEL "^Origin:[[:space:]]*compat:probe\." "native children inherit the label"
yes RELABEL DIRECT 'relabel refused' "a labelled program cannot take the secret service's label"
yes DIRECT STATUS 'err=denied' "vaultd refuses a Linux program that asks directly"
no DIRECT STATUS "ok=1|$LOGIN_HEX" "... and gives it no login"
yes STATUS TOOL 'state=open' "status answers"
no STATUS TOOL 'logins=|passkeys=|revision=' "... without the number of logins and passkeys"
yes TOOL TAKEOVER 'err=denied' "vaultctl started by a Linux program is refused"
no TOOL TAKEOVER "$LOGIN_HEX" "... and shows no login"
yes TAKEOVER DONE 'ptrace Operation not permitted' "a Linux program cannot trace a process with another label"
yes TAKEOVER DONE 'vmread refused' "... nor read its memory"
summary_emit "$pass" "$fail"
[ "$fail" -eq 0 ]
