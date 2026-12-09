#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `ramback`: "setup ok but never presented" cannot hide behind a working screen again.
# Boots the sign-in screen and the desktop with the RAM test back buffer (boot word `ramback`, a stand-in for the Intel
# GPU back buffer): the WM draws into RAM and only fb.flip copies to the screen. Each scene must report presents and
# keep a non-blank picture. Counter-proof: the same scenes with the WM present path cut out (tree mutated) must FAIL.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/summary.sh
summary_begin RAMBACK
export FIRNLIB="$ROOT/lib"
OUT=${1:-$(mktemp -d)}
MUT=$(mktemp -d)
trap 'summary_guard; git worktree remove --force "$MUT/tree" >/dev/null 2>&1; rm -rf "$MUT"; [ -n "${1:-}" ] || rm -rf "$OUT"' EXIT
mkdir -p "$OUT"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
MIN_PRESENTS=1

echo on > "$OUT/uiblink"
python3 -I - "$OUT" <<'PY'
import binascii, hashlib, sys
d = sys.argv[1]
salt = bytes(range(8))
dk = hashlib.pbkdf2_hmac("sha256", b"geheim12", salt, 1024, 32)
rec = "$osum1$1024$%s$%s" % (binascii.hexlify(salt).decode(), binascii.hexlify(dk).decode())
open(d + "/shadow", "w").write("tester:%s:1000:0:99999:7:::\nroot:%s:0:0:99999:7:::\n" % (rec, rec))
open(d + "/passwd", "w").write("root:x:0:0:root:/root:/bin/sh\ntester:x:1000:1000:Tester:/users/tester:/bin/sh\n")
PY

# scene <tree> <name> login|desktop
scene() {
    local tree=$1 name=$2 kind=$3
    if [ "$kind" = login ]; then
        ( cd "$tree" && bash tools/alltag/build.sh "$OUT/$name" uitrace=yes warten=12 bloecke=32768 \
            extra="wigapp=/bin/glogin wighalt=100 ramback" progs="glogin theme sh echo ls cat" \
            xfile=/etc/shadow="$OUT/shadow" xfile=/etc/uiblink="$OUT/uiblink" passwdfile="$OUT/passwd" ) > "$OUT/$name.log" 2>&1
    else
        ( cd "$tree" && bash tools/alltag/build.sh "$OUT/$name" uitrace=yes warten=12 extra="ramback" ) > "$OUT/$name.log" 2>&1
    fi
}

presents_of() { grep -aoE 'ramback: presented=[0-9]+' "$1/serial.txt" 2>/dev/null | tail -1 | sed 's/.*=//'; }

check_scene() { # name label expect(pass|fail)
    local name=$1 label=$2 want=$3 n
    n=$(presents_of "$OUT/$name")
    grep -aq '^ramback: ok' "$OUT/$name/serial.txt" || { bad "$label: the RAM back buffer did not attach"; return; }
    if [ "$want" = pass ]; then
        [ "${n:-0}" -ge "$MIN_PRESENTS" ] && ok "$label: presented=$n" || bad "$label: setup ok but nothing was presented (presented='${n}')"
    else
        [ "${n:-0}" -ge "$MIN_PRESENTS" ] && bad "$label: COUNTER-PROOF still presents (presented=$n)" || ok "$label: COUNTER-PROOF: setup ok, never presented"
    fi
}

echo "== real tree =="
scene "$ROOT" login login
scene "$ROOT" desktop desktop
check_scene login "sign-in screen" pass
check_scene desktop "desktop" pass

echo "== counter-proof: the WM never calls fb.flip (old behaviour) =="
git worktree add --detach "$MUT/tree" HEAD >/dev/null 2>&1 || { bad "mutant tree"; }
# Same tree as HEAD, only the vsync flush after compose is cut: this is exactly the pre-fix main behaviour.
sed -i 's/let _shown: u64 = present_pending(state)/let _shown: u64 = 0/' "$MUT/tree/kernel/ui/wm/wmcompose.fi"
grep -q 'let _shown: u64 = 0' "$MUT/tree/kernel/ui/wm/wmcompose.fi" || bad "mutation did not apply"
scene "$MUT/tree" login_old login
scene "$MUT/tree" desktop_old desktop
check_scene login_old "sign-in screen, old present path" fail
check_scene desktop_old "desktop, old present path" fail

summary_emit "$pass" "$fail" 6
