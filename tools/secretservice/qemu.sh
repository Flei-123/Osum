#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `secretservice`: Linux apps keep passwords in the OrientOS vault through org.freedesktop.secrets. Debian's
# secret-tool stores, finds, reads and deletes; an Electron app encrypts with a key from the vault and can still
# decrypt after a restart; a second app, a hostile D-Bus client and a cancelled prompt get nothing.
#   SECRETSERVICE_WD=<dir>   keep and reuse the prepared guest root (default: a temporary one)
#   SECRETSERVICE_OUT=<dir>  keep serial log and screenshots there
#   Run it through /root/jarvis/bin/heavy.
set -uo pipefail
cd "$(dirname "$0")/../.."
HERE=tools/secretservice
. tools/lib/summary.sh
summary_begin SECRETSERVICE
T=$(mktemp -d)
WD=${SECRETSERVICE_WD:-$T/wd}
OUT=${SECRETSERVICE_OUT:-$T/out}
RUNNER=""
cleanup() {
    summary_guard
    [ -n "$RUNNER" ] && kill "$RUNNER" 2>/dev/null
    rm -rf "$T"
}
trap cleanup EXIT
mkdir -p "$OUT"
pass=0; fail=0
ok() { pass=$((pass + 1)); printf '  OK    %s\n' "$*"; }
bad() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$*"; }
die() { bad "$1"; tail -8 "$2" | sed 's/^/        /'; summary_emit "$pass" "$fail"; exit 1; }
for tool in musl-gcc gcc dpkg-deb socat; do
    command -v "$tool" > /dev/null || { echo "SECRETSERVICE: skipped, $tool is missing"; summary_note skipped; exit 0; }
done
MAIN_PW=vault-pw-6284

[ -r "$WD/spec.txt" ] || bash $HERE/prep.sh "$WD" > "$T/prep.log" 2>&1 || die "guest root" "$T/prep.log"
musl-gcc -static -O2 -nostartfiles -T tools/foreign/osum.ld -Wl,--build-id=none -o "$T/setsess" \
    tools/foreign/start.s tools/foreign/osum_main.c tools/actionbus/setsess.c > "$T/setsess.log" 2>&1 \
    || die "setsess" "$T/setsess.log"
musl-gcc -static -no-pie -O2 -o "$T/probe" $HERE/guest/probe.c > "$T/probe.log" 2>&1 || die "probe" "$T/probe.log"
printf 'first-7391' > "$T/a1.txt"
printf 'second-8402' > "$T/a2.txt"
printf 'kib=64\npasses=1\nlanes=1\n' > "$T/kdf"

EXTRA="/bin/setsess=$T/setsess@755 /usr/bin/probe=$T/probe@755 /etc/vault/@755 /etc/vault/kdf=$T/kdf@644"
for dir in /t/ /apps/ /apps/secdemo.osp/ /secrets/ /usr/share/locale/ /usr/share/locale/en/; do EXTRA="$EXTRA $dir@755"; done
EXTRA="$EXTRA /apps/secdemo.osp/lx.app=$WD/root/apps/secdemo.osp/lx.app@644"
EXTRA="$EXTRA /usr/share/locale/en/messages=locale/en/messages@644 /t/a1.txt=$T/a1.txt@644 /t/a2.txt=$T/a2.txt@644"
for f in wait check logs; do EXTRA="$EXTRA /t/$f.sh=$HERE/guest/$f.sh@755"; done
{ cat $HERE/guest/session.sh; echo 'echo FX-END'; } > "$T/start.sh"
SER=$OUT/ser.txt
SPEC="$WD/spec.txt" GUI=1 GUI_EXTRA="lxapp portald secretd vaultd vaultctl vaultprompt su" DONE=FX-END DRIVE=ahci \
    BLOCKS=${BLOCKS:-3000000} INODES=${INODES:-60000} MEM=${MEM:-4096} SMP=${SMP:-4} TMO=${TMO:-1500} EXTRA="$EXTRA" \
    KARGS="gfx disp wm wmdauer wmshell osum vfs bus script=sh /etc/fx.sh;exit" \
    bash tools/linuxapps/run.sh "$WD" "$T/start.sh" "$OUT" > "$OUT/run.log" 2>&1 &
RUNNER=$!

prompts_after() { sed -n "/SS ask $1/,\$p" "$SER" 2>/dev/null | grep -ac 'vaultprompt: ready'; }
answer() { # <marker> <sendkeys steps...>: waits for the prompt that follows "SS ask <marker>", then types
    local marker=$1
    shift
    until [ "$(prompts_after "$marker")" -gt 0 ]; do
        kill -0 "$RUNNER" 2>/dev/null || return 1
        sleep 1
    done
    sleep 2
    socat - "UNIX-CONNECT:$OUT/mon.sock" > /dev/null 2>&1 <<< "screendump $OUT/$marker.ppm"
    python3 -I tools/linuxapps/sendkeys.py "$OUT/mon.sock" "$@"
    sleep 1
    socat - "UNIX-CONNECT:$OUT/mon.sock" > /dev/null 2>&1 <<< "screendump $OUT/$marker-after.ppm"
}
answer create type "$MAIN_PW" key tab type "$MAIN_PW" key ret
answer cancel key esc
answer unlock type "$MAIN_PW" key ret
wait "$RUNNER"
RUNNER=""

has() { grep -qaE -- "$1" "$SER" 2>/dev/null; }
check() { if has "$1"; then ok "$2"; else bad "$2 -- '$1' missing"; fi; }
guest() { check "SS ok $1([[:space:]]|\$)" "$2"; }
check "SS end" "guest script ran to the end"
guest electron-backend "Electron's safeStorage uses the Secret Service, not basic_text"
guest electron-key-in-vault "... and encrypts with the key from the vault"
guest lookup-own "secret-tool reads back what it stored"
guest replace-own "storing again with the same attributes replaces the item"
guest search-own "secret-tool finds its item"
guest other-app-lookup "another app with the same attributes reads nothing"
guest other-app-search "... and finds nothing"
guest item-path "the hostile client knows the path of A's item"
check 'ATTACK SearchItems own-attributes count=0' "hostile client: A's attributes find nothing"
check 'ATTACK SearchItems everything count=0' "hostile client: an empty search finds nothing"
for what in GetSecret SetSecret GetAll SetLabel Delete; do
    check "ATTACK $what refused org.freedesktop.Secret.Error.NoSuchObject" "hostile client: $what on A's item path"
done
check 'ATTACK GetSecrets count=0' "hostile client: GetSecrets with A's item path"
check 'ATTACK RequestName reply=3' "hostile client: cannot take over the service name"
check 'ATTACK forged-pid victims=[1-9][0-9]* count=0' "hostile client: forged answers in the bus's name change nothing"
guest own-item-untouched "after all that A still has its item"
[ "$(grep -ac 'err=denied' "$SER")" -ge 2 ] && ok "asking vaultd directly is refused, also with a made-up owner" || bad "direct requests to vaultd"
guest cancel-gives-nothing "locked vault, prompt cancelled: no secret"
guest cancel-is-an-error "... and the app hears 'locked', not 'not found'"
guest electron-decrypts-after-restart "after a restart of vaultd and app Electron decrypts the old text"
guest lookup-after-restart "secret-tool's item survived the restart"
guest cleared "secret-tool deletes its item"
guest logs-collected "the guest's log files were read"
guest no-secret-in-logs "no secret in the guest's log files"
if grep -qaE "first-7391|second-8402|electron-plain|$MAIN_PW" "$SER"; then bad "a secret is on the serial log"; else ok "no secret on the serial log"; fi
[ "$fail" -eq 0 ] || { grep -aE '^(SS|ATTACK|secretd|vaultprompt)' "$SER" | tail -60; grep -a 'user fault' "$SER" | head -3; tail -5 "$OUT/run.log"; }
summary_emit "$pass" "$fail"
[ "$fail" -eq 0 ]
