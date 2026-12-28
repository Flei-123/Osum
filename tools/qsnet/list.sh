#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="$PWD/lib"
export OSUM_TESTBED=on
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
export DESIGNBUILD="$TMPD/build"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
FIRMWARE_PATH=/lib/firmware/intel/iwlwifi/iwlwifi-8265-36.ucode
SCALE=${1:-1}   # 1, 2 or 15 (= 150 percent, picked by the kernel from a 293x165 mm EDID)
RES=1280x800; [ "$SCALE" != 1 ] && RES=1920x1080
SCALE_ARG="uiscale=$SCALE"; EDID_ARG=""
if [ "$SCALE" = 15 ]; then SCALE_ARG=""; EDID_ARG=" edid=$(python3 -I tools/fracscale/edid.py 293 165)"; fi
HALT=400; [ "$SCALE" != 1 ] && HALT=800
FAKE_COUNT=${QSNETLIST_FAKE:-14}

. tools/lib/firnenv.sh
mkdir -p "$TMPD/blobs"
python3 -I tools/iwlfh/ref.py gen "$TMPD/blobs" > "$TMPD/blobs.log" 2>&1 || { bad "firmware reference blobs"; echo "QSNETLIST: $pass passed, $fail failed"; exit 1; }
printf '%s' "$FAKE_COUNT" > "$TMPD/fakecount"
printf 'P\t1\tFake-01\tsecretpass1\nP\t0\tFake-02\tsecretpass2\n' > "$TMPD/profiles"

{
    echo "warteauf 'taskbar: steht|taskbar: geom' || 120"
    echo "warte 5"
    echo "taste meta_l-a"
    echo "warteauf 'qs: open' || 30"
    echo "warte 2"
    echo "klickauf qskachel1"
    echo "warteauf 'qsnet: page open' || 30"
    echo "warteauf 'qsnet: state=[0-9]+ kind=[0-9]+ rows=[1-9]' || 150"
    echo "warte 4"
    echo "foto list0"
    echo "klickauf qsnetkey60"; echo "warte 3"; echo "foto hover0"
    echo "klickauf qsnetkey45"; echo "warte 2"
    echo "rad -3"; echo "warte 2"; echo "foto list1"
    echo "rad 6"; echo "warte 2"; echo "foto list2"
    echo "klickauf qsnetkey60"; echo "warte 3"; echo "foto pw0"
    echo "klickauf qsnetkey41"; echo "tippe abc"; echo "klickauf qsnetkey42"; echo "warte 2"; echo "foto short0"
    echo "klickauf qsnetkey45"; echo "warte 2"; echo "foto closed0"
    echo "klickauf qsnetkey61"; echo "warte 3"; echo "foto saved1"
    echo "klickauf qsnetkey57"; echo "warte 2"; echo "foto auto1"
    echo "klickauf qsnetkey59"; echo "warte 3"; echo "foto forgot1"
    echo "klickauf qsnetkey61"; echo "warte 3"; echo "foto pw1"
    echo "klickauf qsnetkey45"; echo "warte 2"
    echo "klickauf qsnetkey62"; echo "warte 3"; echo "foto saved2"
    echo "klickauf qsnetkey58"; echo "warte 4"; echo "foto go2"
} > "$TMPD/script.txt"

D="$TMPD/out"
mkdir -p "$D"
# The iwlwifi blob plus the default programs overflow the 28 MB audit image ("mkfs: the disk is full").
AUDIT_DISK_BLOCKS=114688 AUDIT_PROC=1 AUDIT_MKFS_EXTRA="/lib/firmware/ /lib/firmware/intel/ /lib/firmware/intel/iwlwifi/ $FIRMWARE_PATH=$TMPD/blobs/v7.bin /etc/qsnetfake=$TMPD/fakecount /etc/wlan.profiles=$TMPD/profiles" \
    bash tools/design/audit.sh "$D" accel=kvm uitrace=yes fs=an extra="iwlfhtest iwlfhbind$EDID_ARG" $SCALE_ARG res="$RES" halt=$HALT \
    drehbuch="$TMPD/script.txt" > "$TMPD/audit.log" 2>&1
S="$D/serial.txt"
if [ -n "${QSNET_OUT:-}" ]; then mkdir -p "$QSNET_OUT/l$SCALE"; cp "$D"/*.ppm "$S" "$QSNET_OUT/l$SCALE/" 2>/dev/null; fi
if [ ! -s "$S" ]; then bad "no serial output: $(tail -3 "$TMPD/audit.log" | tr "\n" " ")"; echo "QSNETLIST: $pass passed, $fail failed"; exit 1; fi

diff_px() {
    python3 -I - "$1" "$2" <<'PY'
import sys
def load(p):
    d = open(p, "rb").read()
    f = []; at = 2
    while len(f) < 3:
        while d[at:at+1].isspace(): at += 1
        s = at
        while not d[at:at+1].isspace(): at += 1
        f.append(int(d[s:at]))
    return f, d[at+1:]
fa, a = load(sys.argv[1]); fb, b = load(sys.argv[2])
if fa != fb:
    print(-1); sys.exit()
print(sum(1 for i in range(0, len(a) - 2, 3) if a[i:i+3] != b[i:i+3]))
PY
}

r=$(python3 -I tools/qsnet/check.py list "$S" "$SCALE" 2>&1)
nfail=$(printf '%s\n' "$r" | grep -c '^FAIL'); nok=$(printf '%s\n' "$r" | grep -c '^OK')
printf '%s\n' "$r" | sed "s/^/  scale $SCALE: /"
if [ "$nfail" -eq 0 ] && [ "$nok" -ge 14 ]; then ok "scale $SCALE: list model -- $nok points hold"
else bad "scale $SCALE: list model: $nfail failed, $nok ok"; fi

ocr_words() {
    python3 -I -c "
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert('L')
im.resize((im.width * 2, im.height * 2)).save(sys.argv[2])" "$1" "$TMPD/words.png" \
        && tesseract "$TMPD/words.png" - --psm 11 2>/dev/null | tr -s ' \n' '\n\n' | sed '/^$/d'
}
ocr_words "$D/list0.ppm" > "$TMPD/words.txt"
r=$(python3 -I tools/qsnet/check.py page "$S" "$SCALE" 2>&1; python3 -I tools/qsnet/check.py names "$TMPD/words.txt" 2>&1)
printf '%s\n' "$r" | sed "s/^/  scale $SCALE: /"
if printf '%s\n' "$r" | grep -q '^FAIL'; then bad "scale $SCALE: rows -- geometry or duplicate names"; else ok "scale $SCALE: rows -- geometry holds, every name drawn once"; fi

a=$(diff_px "$D/list1.ppm" "$D/list2.ppm")
if [ "${a:--1}" -gt 3000 ]; then ok "scale $SCALE: scrolled and unscrolled pictures differ ($a pixels)"; else bad "scale $SCALE: the picture did not change between the scrolled and the top state (${a:--1})"; fi
c=$(diff_px "$D/list2.ppm" "$D/pw0.ppm")
if [ "${c:--1}" -gt 3000 ]; then ok "scale $SCALE: a click opens the inline panel ($c pixels differ)"; else bad "scale $SCALE: no visible panel (${c:--1})"; fi
if grep -aqE 'CRASH|EXCEPTION' "$S"; then bad "scale $SCALE: crash lines in serial"; else ok "scale $SCALE: no crash lines"; fi
if python3 -I tools/qsnet/check.py selftest > "$TMPD/selftest.txt" 2>&1; then ok "the checker refuses a list under the header, lost gaps, a cut off foot and a name drawn twice"
else bad "checker selftest"; cat "$TMPD/selftest.txt"; fi
echo "QSNETLIST: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
