#!/usr/bin/env bash
#
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh

SEK=60
HZ=1000
CHROME_SHARE_MAX_PCT=3
KERN=""
ROOT=""
AUS=""
while [ $# -gt 0 ]; do
    case $1 in
        --kern) KERN=$2; shift 2 ;;
        --root) ROOT=$2; shift 2 ;;
        --sek) SEK=$2; shift 2 ;;
        --hz) HZ=$2; shift 2 ;;
        --aus) AUS=$2; shift 2 ;;
        *) echo "unknown: $1"; exit 2 ;;
    esac
done
TMPD=${AUS:-$(mktemp -d)}
. tools/lib/tmpdir.sh
osum_tmp_guard "${AUS:-}" "$TMPD"
mkdir -p "$TMPD"

pass=0
fail=0
ok() { pass=$((pass + 1)); printf '  \033[32mok\033[0m   %s\n' "$*"; }
bad() { fail=$((fail + 1)); printf '  \033[31mNEIN\033[0m %s\n' "$*"; }
is() { # was ist soll
    if [ "${2:-}" = "$3" ]; then ok "$1: $2"; else bad "$1: '${2:-leer}' (erwartet $3)"; fi
}
gt() { # was ist mehr-als
    if [ -n "${2:-}" ] && [ "$2" -gt "$3" ] 2>/dev/null; then ok "$1: $2 (> $3)"; else bad "$1: '${2:-leer}' (soll > $3)"; fi
}
hat() { # datei muster text
    if grep -qa "$2" "$1" 2>/dev/null; then ok "$3"; else bad "$3 -- '$2' fehlt in $1"; fi
}
zahl() {
    grep -a "^$2 " "$1" | tail -1 | sed -n "s/.*[ ]$3 *\([0-9][0-9]*\).*/\1/p"
}

if ! command -v qemu-system-x86_64 >/dev/null 2>&1; then
    echo "BLECH2: skipped, qemu-system-x86_64 missing"; exit 0
fi

echo "== 1. bauen =="
if [ -z "$KERN" ]; then
    if UITRACE=1 bash tools/usbimg/build.sh "$TMPD/bau" > "$TMPD/build.txt" 2>&1; then
        ok "tools/usbimg/build.sh runs through (kernel, root, osboot.cfg)"
    else
        bad "das Abbild cannot be built"
        tail -20 "$TMPD/build.txt"
        echo "BLECH2: $pass bestanden, $fail gescheitert"
        exit 1
    fi
    KERN="$TMPD/bau/osum.mb"
    ROOT="$TMPD/bau/root.img"
    L=$(grep -E '^entry ' "$TMPD/bau/osboot.cfg" | sed 's|^entry ||' \
        | awk '{ if (length($0) > m) m = length($0) } END { print m }')
    if [ "${L:-99}" -le 60 ]; then
        ok "osboot.cfg: laengster Menueeintrag $L Zeichen (<= 60)"
    else
        bad "osboot.cfg: laengster Menueeintrag $L Zeichen (> 60)"
    fi
    grep -E '^entry ' "$TMPD/bau/osboot.cfg" | sed 's|^entry ||' | sed 's/^/       /'
else
    ok "kernel and root handed over: $KERN, $ROOT"
fi

echo
echo "== 2. drei Laeufe, gleichzeitig ($SEK s, QMP $HZ Hz) =="
bash tools/metal2/lauf.sh "$TMPD/A" "$KERN" "$ROOT" "$SEK" "$HZ" "" \
    klickfeld=1800,700,3300,1250 klick_ms=2000 tasten=20 > "$TMPD/A.out" 2>&1 &
bash tools/metal2/lauf.sh "$TMPD/B" "$KERN" "$ROOT" "$SEK" 1 "mausflut=1000" \
    klick_ms=9999999 heim=0 > "$TMPD/B.out" 2>&1 &
bash tools/metal2/lauf.sh "$TMPD/C" "$KERN" "$ROOT" "$SEK" 1 "mausflut=4000" \
    klick_ms=9999999 heim=0 > "$TMPD/C.out" 2>&1 &
wait

echo
echo "== 3. A: the QMP mouse =="
A="$TMPD/A"
sed 's/^/       /' "$A/maus.txt"
grep -a '^[247] \|^16 \|^23 ' "$A/tafel.txt" | sed 's/^/       /'
klicks=$(sed -n 's/.* klicks=\([0-9]*\).*/\1/p' "$A/maus.txt")
rate=$(sed -n 's/.* rate_hz=\([0-9]*\).*/\1/p' "$A/maus.txt")
gt "der Strom hat QEMU wirklich erreicht (Hz)" "$rate" 300
hat "$A/serial.txt" 'taskbar: STUCK' "die Leiste steht"
gt "Berichte der USB-Maus im Kern (Zeile 1 BER)" "$(zahl "$A/tafel.txt" 1 BER)" 1000
gt "Ereignisse in Fensterringe gelegt (Zeile 4 RING)" "$(zahl "$A/tafel.txt" 4 RING)" 100
is "und daraus VERLOREN (Zeile 4 VERL)" "$(zahl "$A/tafel.txt" 4 VERL)" 0
gt "Bewegungen zusammengefasst statt verloren (Zeile 4 KOAL)" "$(zahl "$A/tafel.txt" 4 KOAL)" 0
is "Klicks beim Zeiger angekommen (Zeile 2 K) == gesendet" "$(zahl "$A/tafel.txt" 2 K)" "$klicks"
kl=$(grep -a 'eingabe:' "$A/serial.txt" | tail -1 | sed -n 's/.* kl=\([0-9]*\).*/\1/p')
is "Klicks in einen Ring gelegt (Puls kl=) == gesendet" "$kl" "$klicks"
is "Tasten im Terminal angekommen (Zeile 11 TAS)" "$(zahl "$A/tafel.txt" 11 TAS)" 20
is "Titel im Band der Tafel (Zeile 7 TK)" "$(zahl "$A/tafel.txt" 7 TK)" 0
is "keine Tafelzeile zu lang (Zeile 23 LG)" "$(zahl "$A/tafel.txt" 23 LG)" 0
hat "$A/serial.txt" 'desk: protokoll tty=' "die Schreibtischprogramme haben ein Protokoll-Terminal"
gt "die taskbar:-Zeilen stehen weiter auf der Leitung" "$(grep -ac '^taskbar: ' "$A/serial.txt")" 50
tka=$(grep -a '^wm: fen i=0 ' "$A/serial.txt" | tail -1 | sed -n 's/.* tka=\([0-9]*\).*/\1/p')
echo "       (alte TK-Zaehlweise in diesem Lauf: tka=$tka -- Schnittfenster rechts vom Titelanfang)"

F=$(grep -a '^wm: fen i=0 ' "$A/serial.txt" | tail -1)
tx=$(printf '%s' "$F" | sed -n 's/.* tx=\([0-9]*\).*/\1/p')
tb=$(printf '%s' "$F" | sed -n 's/.* tb=\([0-9]*\).*/\1/p')
tp=$(printf '%s' "$F" | sed -n 's/.* tp=\([0-9]*\).*/\1/p')
tf=$(printf '%s' "$F" | sed -n 's/.* tf=\(0x[0-9a-f]*\).*/\1/p')
tg=$(printf '%s' "$F" | sed -n 's/.* tg=\(0x[0-9a-f]*\).*/\1/p')
rgb() { python3 -c "v=int('$1',16); print((v>>16)&255,(v>>8)&255,v&255)"; }
if [ -n "$tx" ] && [ -f "$A/shot.ppm" ]; then
    aus=$(python3 tools/gfx/checkshot.py tchain "$A/shot.ppm" assets/osum-sans.ttf \
        "$tp" "$tx" "$tb" $(rgb "$tf") $(rgb "$tg") "Terminal -- sh" 2>&1)
    if [ $? -eq 0 ]; then
        ok "der Titel 'Terminal -- sh' steht vollstaendig im Bild bei $tx,$tb -- $aus"
    else
        bad "the title in the image is wrong: $aus"
    fi
else
    bad "no title location (wm: fen tx=) or no image"
fi

W=$(grep -a '^wm: fen i=0 ' "$A/serial.txt" | tail -1)
wx=$(printf '%s' "$W" | sed -n 's/.* x=\([0-9]*\).*/\1/p')
wy=$(printf '%s' "$W" | sed -n 's/.* y=\([0-9]*\).*/\1/p')
ww=$(printf '%s' "$W" | sed -n 's/.* w=\([0-9]*\).*/\1/p')
if [ -n "$wx" ] && [ -f "$A/shot.ppm" ]; then
    tinte=$(python3 - "$A/shot.ppm" "$wx" "$wy" "$ww" <<'PY'
import sys
d = open(sys.argv[1], 'rb').read()
p = d.split(b'\n', 3); W, H = map(int, p[1].split()); px = p[3]
wx, wy, ww = int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4])
def at(x, y):
    i = (y * W + x) * 3; return px[i:i+3]
x0 = wx + 4 + 22 * 20; x1 = wx + 4 + ww - 8
y0 = wy + 44 + 4; y1 = min(wy + 44 + 700, H - 100)
bgs = set()
for y in range(y0, y1):
    bgs.add(at(x1 - 2, y))
n = sum(1 for y in range(y0, y1) for x in range(x0, x1) if at(x, y) not in bgs)
print(n)
PY
)
    if [ "${tinte:-999}" -le 200 ]; then
        ok "no measurement lines right of column 22 in the terminal (ink $tinte, only the pointer)"
    else
        bad "ink right of column 22 in the terminal (measurement lines): $tinte (expected <= 200)"
    fi
else
    bad "no window geometry for the terminal"
fi

for lauf in B C; do
    echo
    echo "== 4. $lauf: der Kernstrom ($([ $lauf = B ] && echo 1000 || echo 4000) Hz) =="
    D="$TMPD/$lauf"
    grep -a '^[247] \|^16 \|^23 ' "$D/tafel.txt" | sed 's/^/       /'
    gt "Pakete beim Zeiger (Zeile 2 M)" "$(zahl "$D/tafel.txt" 2 M)" 20000
    gt "Klicks beim Zeiger (Zeile 2 K)" "$(zahl "$D/tafel.txt" 2 K)" 100
    downs=$(zahl "$D/tafel.txt" 2 D); presses=$(zahl "$D/tafel.txt" 2 K)
    # Presses on window chrome (drag, buttons, edges) are consumed by the WM and never queued, so D may stay a little below K.
    if [ -n "$downs" ] && [ -n "$presses" ] && [ "$downs" -le "$presses" ] && [ $(( (presses - downs) * 100 )) -le $(( presses * CHROME_SHARE_MAX_PCT )) ]; then
        ok "Klicks in einen Ring gelegt (Zeile 2 D): $downs of $presses (chrome presses stay out)"
    else
        bad "Klicks in einen Ring gelegt (Zeile 2 D): '${downs:-leer}' (K $presses, at most $CHROME_SHARE_MAX_PCT % below)"
    fi
    is "VERLOREN (Zeile 4 VERL)" "$(zahl "$D/tafel.txt" 4 VERL)" 0
    gt "zusammengefasst (Zeile 4 KOAL)" "$(zahl "$D/tafel.txt" 4 KOAL)" 10000
    is "Titel im Band (Zeile 7 TK)" "$(zahl "$D/tafel.txt" 7 TK)" 0
    is "keine Tafelzeile zu lang (Zeile 23 LG)" "$(zahl "$D/tafel.txt" 23 LG)" 0
    hat "$D/serial.txt" '^tafel: 23 [A-Z]* *WA 0 ' "kein Stapelueberlauf (WA 0)"
done

echo
echo "== 5. the timer (line 16), for classification =="
for lauf in A B C; do
    printf '       %s: %s\n' "$lauf" "$(grep -a '^16 ' "$TMPD/$lauf/tafel.txt" | tail -1)"
done
echo "       VERL are marks that the cycle counter had to catch up; LM says in which"
echo "       second last. Under KVM this comes from the host (the kernel does not catch up"
echo "       LAPIC marks when the vCPU is stopped); the clock stays right (line 19 RTC == KRN)."

echo
echo "Bilder: $TMPD/A/shot.png  $TMPD/B/shot.png  $TMPD/C/shot.png"
echo "BLECH2: $pass bestanden, $fail gescheitert"
[ "$fail" -eq 0 ]
