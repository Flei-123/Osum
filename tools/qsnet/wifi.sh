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
SCALE=${1:-1}
KEY_HEAD=69  # qsnbase.K_PHEAD: header of the open network
RES=1280x800; [ "$SCALE" != 1 ] && RES=1920x1080

. tools/lib/firnenv.sh
mkdir -p "$TMPD/blobs"
python3 -I tools/iwlfh/ref.py gen "$TMPD/blobs" > "$TMPD/blobs.log" 2>&1 || { bad "firmware reference blobs"; echo "QSNETWIFI: $pass passed, $fail failed"; exit 1; }

{
    echo "warteauf 'taskbar: steht|taskbar: geom' || 120"
    echo "warte 5"
    echo "taste meta_l-a"
    echo "warteauf 'qs: open' || 30"
    echo "warte 2"
    echo "foto early"
    echo "klickauf qskachel1"
    echo "warteauf 'qsnet: page open' || 30"
    echo "warteauf 'qsnet: state=[0-9]+ kind=[0-9]+ rows=[1-9]' || 150"
    echo "warte 4"
    echo "foto list"
    echo "klickauf qsnetkey60"; echo "warte 3"; echo "foto pick0"
    echo "klickauf qsnetkey41"; echo "tippe abc"; echo "klickauf qsnetkey42"; echo "warte 2"; echo "foto short0"
    echo "klickauf qsnetkey45"; echo "warte 2"; echo "foto cancel0"
    echo "klickauf qsnetkey61"; echo "warte 3"; echo "foto pick1"
    echo "klickauf qsnetkey62"; echo "warte 3"; echo "foto pick2"
    echo "klickauf qsnetkey41"; echo "tippe abc"; echo "klickauf qsnetkey42"; echo "warte 2"; echo "foto short2"
    echo "klickauf qsnetkey41"; echo "tippe defgh123"; echo "klickauf qsnetkey42"; echo "warte 3"
    echo "warteauf 'qsnet: link failed' || 90"; echo "warte 3"; echo "foto badpw"
    echo "klickauf qsnetkey45"; echo "warte 3"; echo "klickauf qsnetkey62"; echo "warte 3"; echo "foto again"
    # Selection: another network folds the open one; the header of the open network folds it (deselect).
    echo "klickauf qsnetkey60"; echo "warte 3"; echo "foto select"
    echo "klickauf qsnetkey$KEY_HEAD"; echo "warte 2"; echo "foto deselect"
    # Success: the right passphrase joins, only then the new profile counts as saved.
    echo "klickauf qsnetkey60"; echo "warte 3"
    echo "klickauf qsnetkey41"; echo "tippe orient-fake-pw1"; echo "klickauf qsnetkey42"
    echo "warteauf 'qsnet: new profile committed' || 90"; echo "warte 2"; echo "foto joined"
} > "$TMPD/script.txt"

D="$TMPD/out"
mkdir -p "$D"
# The iwlwifi blob plus the default programs overflow the 28 MB audit image ("mkfs: the disk is full").
AUDIT_DISK_BLOCKS=114688 AUDIT_PROC=1 AUDIT_MKFS_EXTRA="/lib/firmware/ /lib/firmware/intel/ /lib/firmware/intel/iwlwifi/ $FIRMWARE_PATH=$TMPD/blobs/v7.bin" \
    bash tools/design/audit.sh "$D" accel=kvm uitrace=yes fs=an extra="iwlfhtest iwlfhbind" uiscale="$SCALE" res="$RES" halt=650 \
    drehbuch="$TMPD/script.txt" > "$TMPD/audit.log" 2>&1
S="$D/serial.txt"
if [ -n "${QSNET_OUT:-}" ]; then mkdir -p "$QSNET_OUT/w$SCALE"; cp "$D"/*.ppm "$S" "$QSNET_OUT/w$SCALE/" 2>/dev/null; fi
if [ ! -s "$S" ]; then bad "no serial output: $(tail -3 "$TMPD/audit.log" | tr "\n" " ")"; echo "QSNETWIFI: $pass passed, $fail failed"; exit 1; fi

ocr() { python3 -I -c "
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert('L')
im = im.resize((im.width * 2, im.height * 2))
im.save(sys.argv[2])" "$1" "$TMPD/ocr.png" && tesseract "$TMPD/ocr.png" - 2>/dev/null; }

if [ -s "$D/list.ppm" ] && ocr "$D/list.ppm" | grep -qi "OrientFake"; then ok "scale $SCALE: the scanned list shows OrientFake"
else bad "scale $SCALE: OrientFake not visible in the list picture"; fi
if [ -s "$D/early.ppm" ] && ocr "$D/early.ppm" | grep -qi "OrientFake"; then bad "scale $SCALE: counter-proof broken: the name is visible with the page closed"
else ok "scale $SCALE: counter-proof -- no network name while the page is closed"; fi
[ "$(grep -ac 'qsnet: pick=' "$S")" -ge 3 ] && ok "scale $SCALE: three rows were picked" || bad "scale $SCALE: fewer than three picks"
grep -aq 'qsnet: box k=41 ' "$S" && ok "scale $SCALE: a secured network opens the password row" || bad "scale $SCALE: no password row appeared"
grep -aq 'qsnet: password short' "$S" && ok "scale $SCALE: a 3 character password is rejected" || bad "scale $SCALE: short password not rejected"
grep -aq 'qsnet: connect rc=0' "$S" && ok "scale $SCALE: a valid password saves the network" || bad "scale $SCALE: no connect after a valid password"
grep -aq 'qsnet: link failed' "$S" && ok "scale $SCALE: no link after the timeout -> the password view returns with an error" || bad "scale $SCALE: no failure report for a wrong password"
if grep -aq 'qsnet: new profile dropped' "$S"; then ok "scale $SCALE: a failed new network is not kept as a profile"
else bad "scale $SCALE: the failed new network stayed saved"; fi
# Single selection and fold: one panel at a time, the header click folds it; nothing is kept for a failed join.
[ "$(grep -ac 'qsnet: deselect' "$S")" = 1 ] && ok "scale $SCALE: a click on the open network's header folds it (deselect)" || bad "scale $SCALE: no deselect after the header click"
if grep -aq 'qsnet: new profile committed' "$S"; then ok "scale $SCALE: the right passphrase joins and the new profile is committed only then"
else bad "scale $SCALE: no committed profile after the right passphrase"; fi
[ "$(grep -ac 'qsnet: new profile dropped' "$S")" = 1 ] && ok "scale $SCALE: exactly the failed join was dropped, the successful one stays" || bad "scale $SCALE: dropped-profile count is not 1"
after=$(awk '/qsnet: link failed/{buf=""; next} {buf=buf $0 "\n"} END{printf "%s", buf}' "$S")
if printf '%s' "$after" | grep -aq 'qsnet: box k=41 '; then ok "scale $SCALE: picking the dropped network asks for the password again"
else bad "scale $SCALE: no password row after picking the dropped network"; fi
if [ -s "$D/badpw.ppm" ] && ocr "$D/badpw.ppm" | grep -qi "failed"; then ok "scale $SCALE: the picture shows the failure message"; else bad "scale $SCALE: no failure message in the picture"; fi
r=$(python3 -I tools/qsfui/netcheck.py "$S" "$SCALE" 2>&1)
nfail=$(printf '%s\n' "$r" | grep -c '^FAIL'); nok=$(printf '%s\n' "$r" | grep -c '^OK')
if [ "$nfail" -eq 0 ] && [ "$nok" -ge 14 ]; then ok "scale $SCALE: network page layout -- $nok points hold (header, rows, footer, no empty space)"
else bad "scale $SCALE: network page layout: $nfail failed, $nok ok"; printf '%s\n' "$r" | grep '^FAIL' | head -8 | sed 's/^/        /'; fi
if grep -aqE 'CRASH|EXCEPTION' "$S"; then bad "scale $SCALE: crash lines in serial"; else ok "scale $SCALE: no crash lines"; fi
echo "QSNETWIFI: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
