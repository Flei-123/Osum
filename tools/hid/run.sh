#!/usr/bin/env bash
#
# Usage:  bash tools/hid/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT

OK=0
FAIL=0
zusage() { # name bedingung-als-text ergebnis(0=gut)
    if [ "$2" -eq 0 ]; then
        OK=$((OK+1)); printf '  ok    %s\n' "$1"
    else
        FAIL=$((FAIL+1)); printf '  FALL  %s\n' "$1"
    fi
}
gleich() { # name erwartet bekommen
    if [ "$2" = "$3" ]; then
        OK=$((OK+1)); printf '  ok    %s (%s)\n' "$1" "$3"
    else
        FAIL=$((FAIL+1)); printf '  FALL  %s: erwartet <%s>, bekommen <%s>\n' \
            "$1" "$2" "$3"
    fi
}

echo "== 0a. every mode word is matched as a whole word"
python3 tools/hid/worte.py kernel
zusage "die Moduswoerter des ganzen Baums sind eindeutig" $?

echo "== 0. the kernel is built"
./tools/build-kernel.sh "$TMPD/osum.mb" > /dev/null || { echo "Bau failed"; exit 1; }
IMG="$TMPD/osum.mb"

lauf() { # name kommandozeile [qemu-args...]
    local name=$1 app=$2
    shift 2
    timeout 60 $QEMU_X86 -kernel "$IMG" -m 256 -append "$app keylog" \
        -serial "file:$TMPD/$name.txt" -display none -no-reboot \
        "$@" -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
    echo $?
}

# ----------------------------------------------------------------------
echo
echo "== 1. the parser against the second parser"
RC=$(lauf zerleger "hidrep nokbd noring3 nofs")
zusage "der Lauf endet sauber (Code 21, bekommen $RC)" \
    "$([ "$RC" = 21 ] && echo 0 || echo 1)"

grep -a '^hidrep: dev=' "$TMPD/zerleger.txt" > "$TMPD/k-kopf.txt"
python3 tools/hid/descs.py kopf > "$TMPD/p-kopf.txt"
grep -a '^hidf:' "$TMPD/zerleger.txt" > "$TMPD/k-feld.txt"
python3 tools/hid/descs.py felder > "$TMPD/p-feld.txt"

NK=$(wc -l < "$TMPD/k-kopf.txt"); NP=$(wc -l < "$TMPD/p-kopf.txt")
NKF=$(wc -l < "$TMPD/k-feld.txt"); NPF=$(wc -l < "$TMPD/p-feld.txt")
zusage "der Kern hat ueberhaupt Kopfzeilen gedruckt ($NK)" \
    "$([ "$NK" -ge 20 ] && echo 0 || echo 1)"
zusage "der Kern hat ueberhaupt Feldzeilen gedruckt ($NKF)" \
    "$([ "$NKF" -ge 40 ] && echo 0 || echo 1)"
gleich "gleich viele Kopfzeilen" "$NP" "$NK"
gleich "gleich viele Feldzeilen" "$NPF" "$NKF"
diff -q "$TMPD/p-kopf.txt" "$TMPD/k-kopf.txt" > /dev/null 2>&1
zusage "JEDE Kopfzeile stimmt mit dem zweiten Zerleger ueberein" $?
diff -q "$TMPD/p-feld.txt" "$TMPD/k-feld.txt" > /dev/null 2>&1
zusage "JEDES Feld stimmt mit dem zweiten Zerleger ueberein" $?
if ! diff -q "$TMPD/p-kopf.txt" "$TMPD/k-kopf.txt" > /dev/null 2>&1; then
    diff "$TMPD/p-kopf.txt" "$TMPD/k-kopf.txt" | head -10
fi
if ! diff -q "$TMPD/p-feld.txt" "$TMPD/k-feld.txt" > /dev/null 2>&1; then
    diff "$TMPD/p-feld.txt" "$TMPD/k-feld.txt" | head -10
fi

# ----------------------------------------------------------------------
echo
echo "== 2. die vierzehn kaputten Beschreibungen"
python3 tools/hid/descs.py fehler > "$TMPD/fehler.txt" 2>&1
zusage "jede kaputte Beschreibung gibt ihre eigene Fehlernummer" $?
sed 's/^/    /' "$TMPD/fehler.txt"
KAP=$(grep -ac '^hidrep: .* ok=0 ' "$TMPD/zerleger.txt")
gleich "vierzehn Beschreibungen fallen durch" "14" "$KAP"
GUT=$(grep -ac '^hidrep: .* ok=1 ' "$TMPD/zerleger.txt")
gleich "sechs gehen durch" "6" "$GUT"
grep -aq 'kernel: done' "$TMPD/zerleger.txt"
zusage "der Kern laeuft nach allen vierzehn weiter" $?

# ----------------------------------------------------------------------
echo
echo "== 3. reports through the same path a device takes"
RC=$(lauf berichte "hidpad nokbd noring3 nofs")
zusage "der Lauf endet sauber (Code 21, bekommen $RC)" \
    "$([ "$RC" = 21 ] && echo 0 || echo 1)"
B="$TMPD/berichte.txt"

ACHT=$(sed -n '/^hidb: nr=0 /q;p' "$B" | grep -ac '^hidev: press ')
gleich "acht Tasten aus EINEM Bericht" "8" "$ACHT"
for u in 0x4 0x5 0x6 0x7 0x8 0x9 0xa 0xb; do
    grep -aq "^hidev: press $u " "$B" || { FAIL=$((FAIL+1)); echo "  CASE  key $u missing"; }
done
OK=$((OK+1)); echo "  ok    all eight usages 0x4..0xb are present individually"
grep -aq '^hidev: press 0xe1 code=0x2a' "$B"
zusage "Umschalt kommt als eigener Abtastcode 0x2a" $?
ZEICHEN=$(grep -ao 'key: .' "$B" | sed 's/key: //' | tr -d '\n')
gleich "die Zeichen, die in der Zeilendisziplin ankommen" "abcdefghIJaxzy^" "$ZEICHEN"
# r157 (H-001): order of the events inside ONE report.
ev_order() { # report name -> usages of the "druck" events of that report
    local n v
    n=$(python3 tools/hid/descs.py nr "$1"); v=$((n-1))
    sed -n "/^hidb: nr=$v /,/^hidb: nr=$n /p" "$B" | grep -a '^hidev: press ' \
        | awk '{printf "%s ", $3}'
}
gleich "r157: Boot-Tastatur: Tasten in Berichtsreihenfolge (x z y)" \
    "0x1b 0x1d 0x1c " "$(ev_order 'boot: Reihenfolge xzy')"
gleich "r157: Zusatztasten vor der Taste im selben Bericht" \
    "0xe0 0xe1 0x4 " "$(ev_order 'boot: Strg+Umschalt+a')"
LOS=$(grep -ac '^hidev: los ' "$B")
zusage "es gibt ueberhaupt ein Loslassen ($LOS Ereignisse)" \
    "$([ "$LOS" -ge 14 ] && echo 0 || echo 1)"

gleich "Super wird zu 0xE0 0x5B, wie kbd.fi es seit NETVIEW kennt" \
    "hidev: press 0xe3 code=0x5b" \
    "$(grep -am1 '^hidev: press 0xe3' "$B")"
HK=$(grep -ac '^hk: super+a' "$B")
gleich "Super+A wird GELATCHT (genau eine hk-Zeile)" "1" "$HK"
AS=$(grep -ao 'key: a' "$B" | wc -l)
gleich "das a unter Super gibt KEIN zusaetzliches Zeichen" "2" "$AS"

gleich "Boot-Maus: dy=-6 wird zu PS/2 +6" "hidev: mouse 0x1 x=0xa y=0x6 r=0x0" \
    "$(grep -am1 '^hidev: mouse 0x1 x=0xa' "$B")"

# ----------------------------------------------------------------------
echo
echo "== 4. das Praezisions-Touchpad"
NAUF=$(python3 tools/hid/descs.py nr "pad: aufsetzen")
NX=$(python3 tools/hid/descs.py nr "pad: +300x -> +100px")
gleich "erster Bericht: aufgesetzt, aber NICHT gesprungen" \
    "hidb: nr=$NAUF desc=3 ok=1" "$(grep -a "^hidb: nr=$NAUF " "$B")"
VOR=$((NAUF-1))
ZW=$(sed -n "/^hidb: nr=$VOR /,/^hidb: nr=$NAUF /p" "$B" | grep -ac '^hidev: mouse')
gleich "beim Aufsetzen wird kein Paket erzeugt" "0" "$ZW"
gleich "+300 Geraeteeinheiten in x werden 100 Bildpunkte" \
    "hidev: mouse 0x0 x=0x64 y=0x0 r=0x0" \
    "$(sed -n "/^hidb: nr=$NX /q;p" "$B" | grep -a '^hidev: mouse' | tail -1)"
grep -aq '^hidev: mouse 0x0 x=0x0 y=0xb5 r=0x0' "$B"
zusage "+150 in y werden 75 Bildpunkte, Vorzeichen gedreht (0xb5)" $?
grep -aq '^hidev: mouse 0x1 x=0x0 y=0x0 r=0x0' "$B"
zusage "der Knopf des Touchpads kommt als Linksklick" $?
grep -aq '^hidev: mouse 0x0 x=0x0 y=0x0 r=0x1' "$B"
zusage "zwei Finger, 120 Einheiten: genau EINE Radrastung" $?
ROLL=$(grep -a 'hidin: ta=' "$B" | sed 's/.*rollen=\([0-9]*\).*/\1/')
gleich "und nur eine" "1" "$ROLL"
UEBER=$(grep -a 'hidin: ta=' "$B" | sed 's/.*over=\([0-9]*\).*/\1/')
gleich "der Ueberlaufbericht (sechs mal 0x01) wird erkannt" "1" "$UEBER"
WEG=$(grep -a 'hidin: ta=' "$B" | sed 's/.*away=\([0-9]*\).*/\1/')
gleich "kein Bericht ging verloren" "0" "$WEG"

# ----------------------------------------------------------------------
echo
echo "== 4b. gestures (L-002 r797): word hidgest, default OFF"
# WITHOUT the word nothing of the gesture section plays and no gesture
# line appears -- the pad path measured above is unchanged.
G0=$(python3 tools/hid/descs.py nr "gest: tap aufsetzen")
gleich "ohne hidgest: kein Gestenbericht wird abgespielt" "0" \
    "$(grep -ac "^hidb: nr=$G0 " "$B")"
gleich "ohne hidgest: keine Gestenzeile" "0" "$(grep -ac '^hidin: geste' "$B")"
gleich "ohne hidgest: genau die Berichte vor dem Gestenteil" "$G0" \
    "$(grep -a '^hidin: end n=' "$B" | sed 's/.*n=//')"

RC=$(lauf gesten "hidpad hidgest nokbd noring3 nofs")
zusage "hidgest: Lauf endet sauber (Code 21, bekommen $RC)" \
    "$([ "$RC" = 21 ] && echo 0 || echo 1)"
G="$TMPD/gesten.txt"
GE=$(python3 tools/hid/descs.py nr "gest: ende")
gleich "hidgest: alle Berichte laufen durch" "ok=1" \
    "$(grep -a "^hidb: nr=$GE " "$G" | sed 's/.* \(ok=[01]\)$/\1/')"
seg() { # events (hidev lines) of the reports [from, to)
    local a b
    a=$(python3 tools/hid/descs.py nr "$1"); b=$(python3 tools/hid/descs.py nr "$2")
    sed -n "/^hidb: nr=$((a-1)) /,/^hidb: nr=$((b-1)) /p" "$G" | grep -a '^hidev: '
}
CL0='hidev: mouse 0x0 x=0x0 y=0x0 r=0x0'
gleich "Tipp mit einem Finger: Linksklick (druecken + loslassen)" \
    "hidev: mouse 0x1 x=0x0 y=0x0 r=0x0|$CL0" \
    "$(seg "gest: tap aufsetzen" "gest: zwei tap aufsetzen" | tr '\n' '|' | sed 's/|$//')"
gleich "Tipp mit zwei Fingern: Rechtsklick" \
    "hidev: mouse 0x2 x=0x0 y=0x0 r=0x0|$CL0" \
    "$(seg "gest: zwei tap aufsetzen" "gest: drei tap aufsetzen" | tr '\n' '|' | sed 's/|$//')"
gleich "Tipp mit drei Fingern: Mittelklick" \
    "hidev: mouse 0x4 x=0x0 y=0x0 r=0x0|$CL0" \
    "$(seg "gest: drei tap aufsetzen" "gest: rand aufsetzen" | tr '\n' '|' | sed 's/|$//')"
gleich "Right edge strip: +300 units with natural=true default -> sub-pixel dy=-2400 (no ps2m wheel; momentum armed)" \
    "hidev: scroll dx=0 dy=-2400" \
    "$(seg "gest: rand aufsetzen" "gest: rollen aufsetzen" | tr '\n' '|' | sed 's/|$//')"
gleich "Two-finger vertical scroll: touchdown ends prior momentum, +200 units with natural=true -> dy=-1600" \
    "hidev: scroll end|hidev: scroll dx=0 dy=-1600" \
    "$(seg "gest: rollen aufsetzen" "gest: seit aufsetzen" | tr '\n' '|' | sed 's/|$//')"
gleich "Two-finger sideways scroll: touchdown ends prior momentum, +200 units with natural=true -> dx=-1066 (no ps2m wheel)" \
    "hidev: scroll end|hidev: scroll dx=-1066 dy=0" \
    "$(seg "gest: seit aufsetzen" "gest: kneifen aufsetzen" | tr '\n' '|' | sed 's/|$//')"
gleich "Pinch out: touchdown ends prior momentum, virtual Ctrl, one wheel notch away (0xf), zoom +200, Ctrl up" \
    "hidev: scroll end|hidev: strg 1|hidev: zoomrad 0xf|hidev: geste zoom d=0xc8|hidev: strg 0" \
    "$(seg "gest: kneifen aufsetzen" "gest: wisch aufsetzen" | tr '\n' '|' | sed 's/|$//')"
gleich "Drei-Finger-Wisch nach links: Aktion 1 (naechstes Fenster, wm.gest_action), EIN Wisch (Richtung 1, 3 Finger)" \
    "hidev: aktion 0x1|hidev: geste wisch 1 n=3" \
    "$(seg "gest: wisch aufsetzen" "gest: handballen aufsetzen" | tr '\n' '|' | sed 's/|$//')"
gleich "Handballen allein (Zuversicht 0): kein Klick, keine Bewegung" "0" \
    "$(seg "gest: handballen aufsetzen" "gest: ballen+finger aufsetzen" | wc -l)"
gleich "Handballen + Finger: der Finger tippt, der Ballen zaehlt nicht" \
    "hidev: mouse 0x1 x=0x0 y=0x0 r=0x0|$CL0" \
    "$(seg "gest: ballen+finger aufsetzen" "gest: ende" | tr '\n' '|' | sed 's/|$//')"
GL=$(grep -a '^hidin: geste an=1' "$G")
gleich "Counter: 6 taps (4 + the tap before dragging + the drag lock tap)" "6" "$(echo "$GL" | sed 's/.* tipp=\([0-9]*\).*/\1/')"
gleich "Zaehler: 2 Rollen" "2" "$(echo "$GL" | sed 's/.* rollen=\([0-9]*\).*/\1/')"
gleich "Zaehler: 1 Seitwaerts-Rollen, 1 waagrechte Rastung" "1/1" \
    "$(echo "$GL" | sed 's/.* seit=\([0-9]*\).*/\1/')/$(echo "$GL" | sed 's/.* hrad=\([0-9]*\).*/\1/')"
gleich "Zaehler: 5 Wische, 2 Kneifen (links/rechts/hoch/runter + links bei ausgeschalteter Aktion; auf + zu)" "5/2" \
    "$(echo "$GL" | sed 's/.* wisch=\([0-9]*\).* zoom=\([0-9]*\).*/\1\/\2/')"
gleich "Zaehler: letzter Wisch = Richtung 1, 3 Finger (259)" "259" \
    "$(echo "$GL" | sed 's/.* letzt=\([0-9]*\).*/\1/')"
gleich "hidgest: kein Bericht ging verloren" "0" \
    "$(grep -a 'hidin: ta=' "$G" | sed 's/.*away=\([0-9]*\).*/\1/')"

# ----------------------------------------------------------------------
echo
echo "== 4c. multi-finger (W-TPSET4): drag, pinch, swipe, corner, option switch mid-run"
# Same replay as 4b (the mf: reports follow "gest: ende"). Expected values are what lib/touchgest decides
# (tools/touchgest/run.sh proves the machine itself); this proves the KERNEL glue: tap-and-drag holds the left
# button, a pinch is a virtual Ctrl + one wheel step, a 3-finger swipe reaches wm.gest_action, the corner press is a
# right click, and the option change in the middle of the script (corner / pinch / swipe3 off) changes all three.
mseg() { seg "$1" "$2" | tr '\n' '|' | sed 's/|$//'; }
gleich "Ziehen: Tipp = Linksklick" "hidev: mouse 0x1 x=0x0 y=0x0 r=0x0|$CL0" \
    "$(mseg "mf: drag tap aufsetzen" "mf: drag aufsetzen")"
gleich "Ziehen: zweites Aufsetzen haelt die linke Taste, Bewegung bei gedrueckter Taste, Loslassen gibt sie frei" \
    "hidev: mouse 0x1 x=0x0 y=0x0 r=0x0|hidev: mouse 0x1 x=0x64 y=0x0 r=0x0|$CL0" \
    "$(mseg "mf: drag aufsetzen" "mf: zu aufsetzen")"
gleich "Zuziehen (-200): Strg runter, EIN Radschritt zur Gegenseite (0x1), Strg hoch beim Abheben" \
    "hidev: strg 1|hidev: zoomrad 0x1|hidev: geste zoom d=0xffffffffffffff38|hidev: strg 0" \
    "$(mseg "mf: zu aufsetzen" "mf: rechts aufsetzen")"
gleich "Wisch rechts: Aktion 2 (vorheriges Fenster)" "hidev: aktion 0x2|hidev: geste wisch 2 n=3" \
    "$(mseg "mf: rechts aufsetzen" "mf: hoch aufsetzen")"
gleich "Wisch hoch: Aktion 3 (Aufgabenansicht)" "hidev: aktion 0x3|hidev: geste wisch 3 n=3" \
    "$(mseg "mf: hoch aufsetzen" "mf: runter aufsetzen")"
gleich "Wisch runter: Aktion 4 (Desktop zeigen)" "hidev: aktion 0x4|hidev: geste wisch 4 n=3" \
    "$(mseg "mf: runter aufsetzen" "mf: ecke aufsetzen")"
gleich "Druck mit dem Finger in der Ecke unten rechts: RECHTE Taste, Loslassen gibt sie frei" \
    "hidev: mouse 0x2 x=0x0 y=0x0 r=0x0|$CL0" "$(mseg "mf: ecke aufsetzen" "mf: mitte aufsetzen")"
gleich "Druck in der Mitte: LINKE Taste" "hidev: mouse 0x1 x=0x0 y=0x0 r=0x0|$CL0" \
    "$(mseg "mf: mitte aufsetzen" "mf: optionen aus")"
gleich "Optionswechsel (Ecke aus): derselbe Druck in der Ecke ist jetzt LINKS" \
    "hidev: mouse 0x1 x=0x0 y=0x0 r=0x0|$CL0" "$(mseg "mf: optionen aus" "mf: aus zu aufsetzen")"
gleich "Optionswechsel (Kneifen aus): kein Strg, kein Rad, kein Zoomereignis" "0" \
    "$(mseg "mf: aus zu aufsetzen" "mf: aus wisch aufsetzen" | tr '|' '\n' | grep -c .)"
gleich "Optionswechsel (Wisch-Aktion aus): der Wisch wird gezaehlt, die Aktion ist 0" \
    "hidev: aktion 0x0|hidev: geste wisch 1 n=3" "$(mseg "mf: aus wisch aufsetzen" "mf: ende")"
MO=$(python3 tools/hid/descs.py nr "mf: optionen aus")
gleich "Strg wird nach dem Optionswechsel nie mehr gedrueckt" "0" \
    "$(sed -n "/^hidb: nr=$((MO-1)) /,\$p" "$G" | grep -ac '^hidev: strg 1')"
echo
echo "== 4d. drag lock (touchpad.draglock): the drag survives a lift, a tap ends it"
gleich "Drag lock: tap = left click" "hidev: mouse 0x1 x=0x0 y=0x0 r=0x0|$CL0" \
    "$(mseg "mf: lock tap down" "mf: lock down")"
gleich "Drag lock: lifting keeps the button, touching down again continues the drag" \
    "hidev: mouse 0x1 x=0x0 y=0x0 r=0x0|hidev: mouse 0x1 x=0x64 y=0x0 r=0x0|hidev: mouse 0x1 x=0x64 y=0x0 r=0x0" \
    "$(mseg "mf: lock down" "mf: lock release down")"
gleich "Drag lock: a tap ends the drag (button released, no extra click)" "$CL0" \
    "$(mseg "mf: lock release down" "mf: lock end")"
LOCKLIB="$TMPD/lib-nolock"
mkdir -p "$LOCKLIB/touchgest"
for d in lib/*; do
    [ "$(basename "$d")" = touchgest ] || ln -s "$ROOT/$d" "$LOCKLIB/$(basename "$d")"
done
cp lib/touchgest/*.fi "$LOCKLIB/touchgest/"
sed -i 's/if d_dlk\[d\] == 0 \&\& d_moved\[d\] != 0 \&\& /if false \&\& /' "$LOCKLIB/touchgest/gest.fi"
grep -q 'if false && drag_hold_ms' "$LOCKLIB/touchgest/gest.fi" || { echo "mutant not applied"; exit 1; }
KERNEL_FIRNLIB="$LOCKLIB" ./tools/build-kernel.sh "$TMPD/nolock.mb" > /dev/null || { echo "Bau failed"; exit 1; }
IMG_KEEP="$IMG"; IMG="$TMPD/nolock.mb"
RC=$(lauf gestennolock "hidpad hidgest nokbd noring3 nofs")
IMG="$IMG_KEEP"
G_KEEP="$G"; G="$TMPD/gestennolock.txt"
gleich "Control without drag lock (old behaviour): lifting releases the button" "1" \
    "$(mseg "mf: lock down" "mf: lock again down" | tr '|' '\n' | grep -c "^$CL0\$")"
G="$G_KEEP"

# legacy path (no hidgest): the corner box also works without the gesture machine
LC=$(python3 tools/hid/descs.py nr "pad: ecke aufsetzen"); LE=$(python3 tools/hid/descs.py nr "pad: ecke abheben")
gleich "Altpfad (ohne hidgest): Druck in der Ecke = rechte Taste, Loslassen gibt sie frei" \
    "hidev: mouse 0x2 x=0x0 y=0x0 r=0x0|$CL0" \
    "$(sed -n "/^hidb: nr=$((LC-1)) /,/^hidb: nr=$LE /p" "$B" | grep -a '^hidev: ' | tr '\n' '|' | sed 's/|$//')"
MF0=$(python3 tools/hid/descs.py nr "mf: drag tap aufsetzen")
# counter-proof: WITHOUT hidgest none of the gesture output exists
gleich "Gegenprobe ohne hidgest: kein Strg, kein Zoomrad, keine Aktion, keine mf-Berichte" "0" \
    "$(grep -ac "^hidev: \(strg\|zoomrad\|aktion\)\|^hidb: nr=$MF0 " "$B")"

# ----------------------------------------------------------------------
echo
echo "== 5. QEMU mit echten Geraeten"
XHCI="-device qemu-xhci"
RC=$(lauf gkbd "usb hidgen nofs noring3" $XHCI -device usb-kbd)
zusage "usb-kbd: Lauf endet sauber ($RC)" \
    "$([ "$RC" = 21 ] && echo 0 || echo 1)"
gleich "usb-kbd: die Beschreibung wird geholt und zerlegt" "1" \
    "$(grep -ac '^hidrep: dev=0 ok=1' "$TMPD/gkbd.txt")"
gleich "usb-kbd: sie ist 63 Oktett lang -- die aus HID 1.11 Anhang B.1" \
    "63" "$(grep -a '^hid: gen=' "$TMPD/gkbd.txt" | sed 's/.*rdlen=\([0-9]*\).*/\1/')"
gleich "usb-kbd: laeuft ueber den generischen Weg" "1" \
    "$(grep -a '^hid: gen=' "$TMPD/gkbd.txt" | sed 's/hid: gen=\([0-9]*\).*/\1/')"
gleich "usb-kbd: erkannt als Tastatur (art=1)" "1" \
    "$(grep -a '^hidrep: dev=0' "$TMPD/gkbd.txt" | sed 's/.* art=\([0-9]*\).*/\1/')"

RC=$(lauf gmaus "usb hidgen nofs noring3" $XHCI -device usb-mouse)
zusage "usb-mouse: Lauf endet sauber ($RC)" \
    "$([ "$RC" = 21 ] && echo 0 || echo 1)"
gleich "usb-mouse: erkannt als Maus (art=2)" "2" \
    "$(grep -a '^hidrep: dev=0' "$TMPD/gmaus.txt" | sed 's/.* art=\([0-9]*\).*/\1/')"

RC=$(lauf gtab "usb hidgen nofs noring3" $XHCI -device usb-tablet)
zusage "usb-tablet: Lauf endet sauber ($RC)" \
    "$([ "$RC" = 21 ] && echo 0 || echo 1)"
grep -aq 'class=03:00:00' "$TMPD/gtab.txt"
zusage "usb-tablet: hat KEIN Boot-Protokoll (Klasse 03:00:00)" $?
gleich "usb-tablet: wird trotzdem angenommen und zerlegt" "1" \
    "$(grep -ac '^hidrep: dev=0 ok=1' "$TMPD/gtab.txt")"
gleich "usb-tablet: haengt am Zeiger" "1" \
    "$(grep -a '^usb: devices=' "$TMPD/gtab.txt" | sed 's/.*mouse=\([0-9]*\).*/\1/')"

RC=$(lauf gtabaus "usb nurboot nofs noring3" $XHCI -device usb-tablet)
gleich "GEGENPROBE nurboot: usb-tablet wird wieder abgelehnt" "0" \
    "$(grep -a '^usb: devices=' "$TMPD/gtabaus.txt" | sed 's/.*mouse=\([0-9]*\).*/\1/')"
gleich "GEGENPROBE nurboot: kein Geraet ueber den Zerleger" "0" \
    "$(grep -a '^hid: gen=' "$TMPD/gtabaus.txt" | sed 's/hid: gen=\([0-9]*\).*/\1/')"
RC=$(lauf gkbdaus "usb nurboot nofs noring3" $XHCI -device usb-kbd)
gleich "GEGENPROBE nurboot: usb-kbd laeuft weiter (Boot-Protokoll)" "1" \
    "$(grep -a '^usb: devices=' "$TMPD/gkbdaus.txt" | sed 's/.*kbd=\([0-9]*\).*/\1/')"

# ----------------------------------------------------------------------
echo
echo "== 6. I2C-HID, as far as QEMU goes"
RC=$(lauf i2ctest "hiddump nokbd noring3 nofs")
zusage "der Lauf endet sauber ($RC)" \
    "$([ "$RC" = 21 ] && echo 0 || echo 1)"
ERW_LEN=$(python3 -c "
import sys; sys.path.insert(0,'tools/hid'); import descs
print(len(descs.ACPI_BLOB))")
ERW_ADR=$(python3 -c "
import sys; sys.path.insert(0,'tools/hid'); import descs
print(' '.join('i2ctest: adr=%s' % hex(a) for a in descs.I2C_ADRESSEN))")
Z=$(grep -a '^i2ctest: length=' "$TMPD/i2ctest.txt")
gleich "die gebaute Tabelle kommt vollstaendig an" \
    "$ERW_LEN" "$(echo "$Z" | sed 's/i2ctest: length=\([0-9]*\).*/\1/')"
gleich "GENAU zwei I2C-Verbindungen -- die drei Koeder fallen weg" "2" \
    "$(echo "$Z" | sed 's/.*treffer=\([0-9]*\).*/\1/')"
gleich "und die Adressen sind die, die drinstehen" "$ERW_ADR" \
    "$(grep -a '^i2ctest: adr=' "$TMPD/i2ctest.txt" | tr '\n' ' ' | sed 's/ $//')"
gleich "die Kennung PNP0C50 wird gefunden" "1" \
    "$(echo "$Z" | sed 's/.*pnp0c50=\([0-9]*\).*/\1/')"
gleich "der Zerleger der HID-ueber-I2C-Beschreibung: 6 von 6" "6" \
    "$(echo "$Z" | sed 's/.*prueb=\([0-9]*\).*/\1/')"

RC=$(lauf i2creal "i2chid nokbd nofs noring3")
zusage "gegen die ECHTEN ACPI-Tabellen: Lauf endet sauber ($RC)" \
    "$([ "$RC" = 21 ] && echo 0 || echo 1)"
R=$(grep -a '^i2chid: controller=' "$TMPD/i2creal.txt")
gleich "kein Designware-Regler in QEMU -- und das wird auch so gesagt" \
    "0" "$(echo "$R" | sed 's/i2chid: controller=\([0-9]*\).*/\1/')"
gleich "keine erfundene I2C-Adresse in der echten DSDT" "0" \
    "$(echo "$R" | sed 's/.* adressen=\([0-9]*\).*/\1/')"
TAB=$(echo "$R" | sed 's/.* tabellen=\([0-9]*\).*/\1/')
zusage "es wurden ueberhaupt Tabellen durchsucht ($TAB) -- sonst waere die
        Null oben wertlos" "$([ "$TAB" -ge 3 ] && echo 0 || echo 1)"

RC=$(lauf i2caus "noi2c i2chid nokbd nofs noring3")
gleich "GEGENPROBE noi2c: die Stufe kehrt sofort zurueck" "1" \
    "$(grep -ac 'i2chid: noi2c' "$TMPD/i2caus.txt")"

# ----------------------------------------------------------------------
echo
echo "== 7. die Latenz, in Mikrosekunden"
RC=$(lauf latenz "hidlat nokbd noring3 nofs")
sed -n 's/^hidlat: /    /p' "$TMPD/latenz.txt"
grep -aq '^hidlat:' "$TMPD/latenz.txt"
zusage "die Latenz wurde gemessen" $?

# ----------------------------------------------------------------------
echo
echo "======================================================================"
echo "  $OK bestanden, $FAIL gefallen"
echo "======================================================================"
[ "$FAIL" -eq 0 ]
