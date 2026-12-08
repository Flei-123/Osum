#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="$PWD/lib"
[ -w /dev/kvm ] && export OSUM_ACCEL=kvm
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0
fail=0
ok() { pass=$((pass + 1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$1"; }

python3 -I - "$T" <<'PY'
import binascii, hashlib, sys
d = sys.argv[1]
salt = bytes(range(8))
dk = hashlib.pbkdf2_hmac("sha256", b"geheim12", salt, 1024, 32)
rec = "$osum1$1024$%s$%s" % (binascii.hexlify(salt).decode(), binascii.hexlify(dk).decode())
open(d + "/shadow", "w").write("tester:%s:1000:0:99999:7:::\nroot:%s:0:0:99999:7:::\n" % (rec, rec))
open(d + "/passwd", "w").write("root:x:0:0:root:/root:/bin/sh\ntester:x:1000:1000:Tester:/users/tester:/bin/sh\n")
PY
echo on > "$T/flag"
EDID=$(python3 -I tools/fracscale/edid.py 293 165)
printf 'warte 5\nfoto base\n' > "$T/book"

for app in glogin lock; do
    bash tools/alltag/build.sh "$T/$app" kbd=yes uitrace=yes warten=6 res=1920x1080 uiscale=1 bloecke=32768 \
        extra="wigapp=/bin/$app wighalt=100 edid=$EDID" progs="$app theme sh echo ls cat" xfile=/etc/shadow="$T/shadow" \
        xfile=/etc/wallpaper=assets/wallpaper-sea.osym passwdfile="$T/passwd" drive="$T/book" > "$T/$app.log" 2>&1
    echo "== $app at 150 percent on 1920x1080"
    if [ ! -s "$T/$app/serial.txt" ]; then bad "$app: no serial output"; continue; fi
    grep -aqE 'fb: skala x1 .* pct=150' "$T/$app/serial.txt" && ok "$app: the kernel runs at 150 percent" || bad "$app: no 150 percent scale line"
    python3 -I tools/signinfrac/check.py "$T/$app/serial.txt" "$app" 1920 1080 | sed 's/^/        /' > "$T/$app.chk"
    cat "$T/$app.chk"
    if grep -q FAIL "$T/$app.chk"; then bad "$app: layout wrong at 150 percent"; else ok "$app: layout fills the screen at 150 percent"; fi
    # the symbols (eye, arrow, power) must sit centred in their 54 px tiles: a rounded integer scale factor would not
    python3 -I tools/lockflicker/icons.py "$T/$app" "$app" 1920 1080 1.5 > "$T/$app.ico" 2>&1; ri=$?
    sed 's/^/        /' "$T/$app.ico"
    [ $ri = 0 ] && ok "$app: symbols centred in their tiles at 150 percent" || bad "$app: a symbol is off centre at 150 percent"
    # SIGNINFRAC_OUT=<dir> keeps the screendump for a visual check
    [ -n "${SIGNINFRAC_OUT:-}" ] && { mkdir -p "$SIGNINFRAC_OUT"; cp "$T/$app/base.ppm" "$SIGNINFRAC_OUT/$app-150.ppm" 2>/dev/null; }
done

# counter-proof: /etc/eyeold draws the eye unscaled in the tile corner, the symbol check must turn red
echo "== lock at 150 percent with /etc/eyeold (counter-proof)"
echo 1 > "$T/old"
bash tools/alltag/build.sh "$T/eyeold" kbd=yes uitrace=yes warten=6 res=1920x1080 uiscale=1 bloecke=32768 \
    extra="wigapp=/bin/lock wighalt=100 edid=$EDID" progs="lock theme sh echo ls cat" xfile=/etc/shadow="$T/shadow" \
    xfile=/etc/wallpaper=assets/wallpaper-sea.osym passwdfile="$T/passwd" xfile=/etc/eyeold="$T/old" drive="$T/book" > "$T/eyeold.log" 2>&1
python3 -I tools/lockflicker/icons.py "$T/eyeold" lock 1920 1080 1.5 > "$T/eyeold.ico" 2>&1; ri=$?
[ -s "$T/eyeold/serial.txt" ] || ri=2
sed 's/^/        /' "$T/eyeold.ico"
[ $ri = 1 ] && ok "counter-proof eyeold: the symbol check turns red" || bad "counter-proof did not turn red (rc=$ri) -- the symbol check is blind"
echo "SIGNINFRAC: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
