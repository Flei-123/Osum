#!/usr/bin/env bash
. "$(dirname "${BASH_SOURCE[0]}")/../lib/brand-env.sh"
set -uo pipefail
OSUM_ACCEL_STILL=${OSUM_ACCEL_STILL:-0} . "$(dirname "${BASH_SOURCE[0]}")/../lib/qemu.sh"   # $QEMU_X86
cd "$(dirname "$0")/../.."

IMG=${1:?platte.img fehlt}
OUT=${2:-/root/dualwork/kette}
mkdir -p "$OUT"

ok=0; bad=0
ok()  { printf '  [ ok ] %s\n' "$*"; ok=$((ok+1)); }
bad() { printf '  [FAIL] %s\n' "$*"; bad=$((bad+1)); }

CODE=/usr/share/OVMF/OVMF_CODE_4M.fd
VARS=/usr/share/OVMF/OVMF_VARS_4M.fd
[ -f "$CODE" ] || { CODE=/usr/share/OVMF/OVMF_CODE.fd; VARS=/usr/share/OVMF/OVMF_VARS.fd; }
cp -f "$VARS" "$OUT/vars.fd"
cp -f "$IMG" "$OUT/platte.img"
rm -f "$OUT/mon" "$OUT/ser.txt" "$OUT/kette.ppm" "$OUT/kette.png"

mon() { printf '%s\n' "$1" | socat -t10 - "UNIX-CONNECT:$OUT/mon" >/dev/null 2>&1; }

$QEMU_X86 -m 512 \
    -drive "if=pflash,format=raw,unit=0,readonly=on,file=$CODE" \
    -drive "if=pflash,format=raw,unit=1,file=$OUT/vars.fd" \
    -drive "file=$OUT/platte.img,format=raw,if=ide,index=0" \
    -serial "file:$OUT/ser.txt" -display none -no-reboot \
    -device VGA,edid=on,xres=1280,yres=800,vgamem_mb=32 \
    -monitor "unix:$OUT/mon,server,nowait" > "$OUT/qemu.log" 2>&1 &
QP=$!

for i in $(seq 1 60); do [ -S "$OUT/mon" ] && break; sleep 1; done
sleep "${WARTE:-4}"

mon 'sendkey spc'
sleep 2
mon 'sendkey down'
sleep 2
mon "screendump $OUT/wahl.ppm"
sleep 2
# 3. Und starten.
mon 'sendkey ret'
sleep "${KETTE_WARTE:-18}"
mon "screendump $OUT/kette.ppm"
sleep 3
kill "$QP" 2>/dev/null; wait "$QP" 2>/dev/null

for n in wahl kette; do
    [ -s "$OUT/$n.ppm" ] || continue
    python3 -c "
from PIL import Image
Image.open('$OUT/$n.ppm').save('$OUT/$n.png')
" 2>/dev/null && rm -f "$OUT/$n.ppm"
done

echo "== what is on the screen after the chain start"
if [ -s "$OUT/kette.png" ]; then
    tesseract "$OUT/kette.png" - 2>/dev/null | grep -v '^\s*$' | head -8 | sed 's/^/        /'
fi
echo "== and on the serial line"
tr -d '\000' < "$OUT/ser.txt" 2>/dev/null | grep -a 'BEWEIS' | head -3 | sed 's/^/        /'

if tr -d '\000' < "$OUT/ser.txt" 2>/dev/null | grep -qa 'KETTENSTART HAT FUNKTIONIERT'; then
    ok "THE CHAIN START RUNS -- the foreign boot manager reports"
else
    bad "the foreign boot manager did not report"
fi
if [ -s "$OUT/kette.png" ] && tesseract "$OUT/kette.png" - 2>/dev/null | grep -qi 'KETTENSTART'; then
    ok "and it is also ON THE SCREEN"
else
    bad "it is not on the screen"
fi
if tr -d '\000' < "$OUT/ser.txt" 2>/dev/null | grep -qa 'desk: start'; then
    bad "it started ${BRAND_PRODUCT} instead of the foreign system"
else
    ok "${BRAND_PRODUCT} was NOT started -- it really was the second entry"
fi

printf '\n=======================================================\n'
printf 'KETTENSTART:  %d gruen, %d rot\n' "$ok" "$bad"
printf '=======================================================\n'
[ "$bad" = 0 ] || exit 1
exit 0
