#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `ramback`: "setup ok but never presented" cannot hide behind a working screen again.
# Boots the sign-in screen and the desktop with the RAM test back buffer (boot word `ramback`, a stand-in for the Intel
# GPU back buffer): the WM draws into RAM and only fb.flip copies to the screen. Real tree: presents keep coming, the
# picture is rich. Counter-proof 1 (WM present cut out): the fb watchdog must hand the screen back (picture still
# rich). Counter-proof 2 (watchdog cut out too = the HP bug): never presented, stale boot-log picture.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/summary.sh
summary_begin RAMBACK
export FIRNLIB="$ROOT/lib"
OUT=${1:-$(mktemp -d)}
MUT=$(mktemp -d)
trap 'summary_guard; git worktree remove --force "$MUT/tree" >/dev/null 2>&1; git worktree remove --force "$MUT/stall" >/dev/null 2>&1; rm -rf "$MUT"; [ -n "${1:-}" ] || rm -rf "$OUT"' EXIT
mkdir -p "$OUT"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
MIN_PRESENTS=8
MIN_COLOURS=64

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

# Distinct colours in the screenshot: the boot log is a handful, a sign-in screen or desktop has hundreds.
colours_of() {
    python3 -I - "$1/desktop.ppm" <<'PY'
import sys
data = open(sys.argv[1], "rb").read()
parts = data.split(b"\n", 3)
body = parts[3]
print(len({body[i:i + 3] for i in range(0, len(body) - 2, 21)}))
PY
}

# check <name> <label> <presents: many|few> <watchdog: quiet|fired> <picture: rich|poor>
check() {
    local name=$1 label=$2 want_presents=$3 want_dog=$4 want_pic=$5 n c dog
    n=$(presents_of "$OUT/$name"); n=${n:-0}
    c=$(colours_of "$OUT/$name"); c=${c:-0}
    grep -aq '^ramback: ok' "$OUT/$name/serial.txt" || { bad "$label: the RAM back buffer did not attach"; return; }
    dog=quiet; grep -aq '^ramback: no present' "$OUT/$name/serial.txt" && dog=fired
    [ "$want_presents" = many ] && [ "$n" -ge "$MIN_PRESENTS" ] && ok "$label: presented=$n" \
        || { [ "$want_presents" = few ] && [ "$n" -lt "$MIN_PRESENTS" ] && ok "$label: presented=$n (setup ok, never presented)" \
        || bad "$label: presented=$n, expected $want_presents"; }
    [ "$dog" = "$want_dog" ] && ok "$label: watchdog $dog" || bad "$label: watchdog $dog, expected $want_dog"
    if [ "$want_pic" = rich ]; then
        [ "$c" -ge "$MIN_COLOURS" ] && ok "$label: picture has $c colours" || bad "$label: picture has only $c colours (frozen boot log?)"
    else
        [ "$c" -lt "$MIN_COLOURS" ] && ok "$label: picture is the stale boot log ($c colours)" || bad "$label: picture has $c colours, expected the stale boot log"
    fi
}

echo "== real tree =="
scene "$ROOT" login login
scene "$ROOT" desktop desktop
check login "sign-in screen" many quiet rich
check desktop "desktop" many quiet rich

echo "== counter-proof 1: the WM never calls fb.flip (old behaviour), watchdog hands the screen back =="
git worktree add --detach "$MUT/tree" HEAD >/dev/null 2>&1 || bad "mutant tree"
sed -i 's/let _shown: u64 = present_pending(state)/let _shown: u64 = 0/' "$MUT/tree/kernel/ui/wm/wmcompose.fi"
grep -q 'let _shown: u64 = 0' "$MUT/tree/kernel/ui/wm/wmcompose.fi" || bad "mutation 1 did not apply"
scene "$MUT/tree" login_cut login
scene "$MUT/tree" desktop_cut desktop
check login_cut "sign-in screen, no present" few fired rich
check desktop_cut "desktop, no present" few fired rich

echo "== counter-proof 3: flips stop after the first presents while the WM keeps drawing, watchdog hands back =="
git worktree add --detach "$MUT/stall" HEAD >/dev/null 2>&1 || bad "stall mutant tree"
sed -i 's/^        fb.flip(state)$/        if wmlayout.gs(state, wmlayout.S_PRESENTS) < 3 {\n            fb.flip(state)\n        }/' "$MUT/stall/kernel/ui/wm/wmcompose.fi"
grep -q 'S_PRESENTS) < 3 {' "$MUT/stall/kernel/ui/wm/wmcompose.fi" || bad "stall mutation did not apply"
scene "$MUT/stall" desktop_stall desktop
check desktop_stall "desktop, flips stop after the first" few fired rich

echo "== counter-proof 2: no present and no watchdog (what the HP did) =="
sed -i 's/^fn tick(state: u64, painted: u64) {$/fn tick(state: u64, painted: u64) {\n    return/' "$MUT/tree/kernel/gfx/fb/fbextwatch.fi"
grep -q '^    return$' "$MUT/tree/kernel/gfx/fb/fbextwatch.fi" || bad "mutation 2 did not apply"
# The WMHOLD demo path presents the first frame through wmframe.present; the HP boot has no such present.
sed -i 's/return wmcompose.present_pending(state)/return 0/' "$MUT/tree/kernel/ui/wm/wmframe.fi"
grep -q 'return 0$' "$MUT/tree/kernel/ui/wm/wmframe.fi" || bad "mutation 3 did not apply"
scene "$MUT/tree" login_dead login
check login_dead "sign-in screen, no present, no watchdog" few quiet poor

summary_emit "$pass" "$fail" 18
