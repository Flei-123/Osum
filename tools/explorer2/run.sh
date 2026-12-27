#!/usr/bin/env bash
#
#   bash tools/explorer2/run.sh [arbeitsverzeichnis]
#
set -uo pipefail
cd "$(dirname "$0")/../.."
export VM_STOP=guest   # the checks read the disk image afterwards (tools/lib/vmstop.sh)
. tools/lib/firnenv.sh
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
OUT=${1:-$(mktemp -d)}
. tools/lib/tmpdir.sh
osum_tmp_guard "${1:-}" "$OUT"
mkdir -p "$OUT"
SHOTS=${EXPLORER2_SHOTS:-${OSUM_OUT:-$ROOT}/.explorer2-shots}
mkdir -p "$SHOTS"
RES=${RES:-1280x800}

pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
hat() { grep -qaE "$2" "$1" 2>/dev/null && ok "$3" || bad "$3 -- missing: $2"; }
letzte() { grep -aoE "$2" "$1" 2>/dev/null | tail -1 | grep -oE '[0-9]+$'; }
groesste() { grep -aoE "$2" "$1" 2>/dev/null | grep -oE '[0-9]+$' | sort -n | tail -1; }

if ! command -v qemu-system-x86_64 >/dev/null 2>&1; then
    echo "EXPLORER-2: skipped, qemu-system-x86_64 is missing"; exit 0
fi
python3 -c "import PIL" 2>/dev/null || {
    echo "EXPLORER-2: skipped, Pillow missing"; exit 0; }

# ------------------------------------------------------------ 1. bauen
echo "== 1. bauen =="
export DESIGNBUILD=${DESIGNBUILD:-$OUT/build}
bash tools/design/capture.sh "$OUT/bau" nurbau=ja res="$RES" \
    > "$OUT/bau.log" 2>&1 \
    || { echo "FAILED: the Bau"; tail -20 "$OUT/bau.log"; exit 1; }
ok "Kern und Programme uebersetzen"

for m in expmodell exporte expakt expdlg fileop; do
    stub="kernel/user/zz_chk_$m.fi"
    printf 'profile app\nimport %s\nfn main() -> i32 {\n    return 0\n}\n' "$m" > "$stub"
    if "$FIRNC" -c --profile=app "$stub" -o "$OUT/$m.o" \
            > "$OUT/e-$m" 2>&1; then
        ok "Baustein $m uebersetzt einzeln"
    else
        bad "Baustein $m uebersetzt einzeln"; head -10 "$OUT/e-$m"
    fi
    rm -f "$stub"
done

echo "== 2. the catalog (de and en) =="
python3 - "$ROOT" "$OUT" <<'PY'
import re, sys, os
root, out = sys.argv[1], sys.argv[2]
def keys(p):
    return set(re.findall(r"^(explorer\.[A-Za-z0-9_.]+)\s*=",
                          open(p, encoding="utf-8").read(), re.M))
de = keys(os.path.join(root, "locale/de/messages"))
en = keys(os.path.join(root, "locale/en/messages"))
open(os.path.join(out, "katalog.txt"), "w").write(
    "de %d\nen %d\nnur_de %s\nnur_en %s\n"
    % (len(de), len(en), sorted(de - en), sorted(en - de)))
PY
kde=$(grep -oE '^de [0-9]+' "$OUT/katalog.txt" | grep -oE '[0-9]+')
[ "${kde:-0}" -ge 60 ] && ok "catalog: $kde keys explorer.*" \
    || bad "catalog: only ${kde:-0} keys"
grep -q 'nur_de \[\]' "$OUT/katalog.txt" \
    && ok "every German key has an English one" \
    || { bad "key missing in en"; grep nur_de "$OUT/katalog.txt"; }
grep -q 'nur_en \[\]' "$OUT/katalog.txt" \
    && ok "every English key has a German one" \
    || { bad "key missing in de"; grep nur_en "$OUT/katalog.txt"; }

echo "== 3. Quelltext: Punkte 2, 11, 12 =="
if grep -qE '^\s*static mut t_(zur|vor|auf):' <(bash tools/structure/srcview.sh kernel/user/explorer.fi); then
    bad "item 12: the text characters < > ^ are still in the source"
else
    ok "item 12: the text characters < > ^ are gone"
fi
grep -qE 'tool\([a-z]+, K_BZUR, LEFT,' <(bash tools/structure/srcview.sh kernel/user/explorer.fi) \
    && ok "item 12: the back button is a symbol of the sign set" \
    || bad "item 12: no symbol buttons in the toolbar"

grep -qE 'io\.rename' kernel/user/expakt.fi \
    && ok "Punkt 2: umbenennen ruft io.rename" \
    || bad "item 2: no io.rename -- it still copies and deletes"
if grep -qE '^fn umbenennen\(' <(bash tools/structure/srcview.sh kernel/user/explorer.fi); then
    bad "item 2: the old function umbenennen() is still in explorer.fi"
else
    ok "item 2: the old function umbenennen() is gone"
fi
if grep -qE 'io\.(create|write_all|unlink)\(' <(bash tools/structure/srcview.sh kernel/user/explorer.fi); then
    bad "item 2: explorer.fi still touches files itself"
else
    ok "item 2: explorer.fi no longer touches any file itself"
fi

me=$(grep -oE '^const MAXENT: u64 = [0-9]+' kernel/user/expmodell.fi | grep -oE '[0-9]+$')
nb=$(grep -oE '^const NAMEB: u64 = [0-9]+' kernel/user/expmodell.fi | grep -oE '[0-9]+$')
hi=$(grep -oE '^const CAP: u64 = [0-9]+' lib/nav/stack.fi | grep -oE '[0-9]+$')
[ "${me:-0}" -ge 4096 ] && ok "Punkt 11: MAXENT = $me" || bad "Punkt 11: MAXENT = ${me:-0}"
[ "${nb:-0}" -ge 256 ]  && ok "Punkt 11: NAMEB = $nb"  || bad "Punkt 11: NAMEB = ${nb:-0}"
[ "${hi:-0}" -ge 32 ]   && ok "Punkt 11: Historie = $hi" || bad "Punkt 11: Historie = ${hi:-0}"
w4=$(grep -cE 'if welches == 4 \{' <(bash tools/structure/srcview.sh kernel/user/explorer.fi))
[ "$w4" -le 1 ] && ok "item 11: the duplicate branch is resolved ($w4 occurrences)" \
    || bad "Punkt 11: 'if welches == 4' steht $w4 mal da, der zweite ist tot"

grep -qE 'fn error_key' kernel/user/expakt.fi \
    && ok "item 8: there is a mapping error code -> catalog text" \
    || bad "item 8: no mapping error code -> text"

# ------------------------------------------------------------ 4. der Lauf
echo "== 4. der Lauf =="
cat > "$OUT/dreh.txt" <<'DREH'
warteauf explorer: ready || 240
warte 8
foto 10-grund
# --- KOPIEREN (Punkt 1): ONE file (row 2 = alpha.txt, the folders bilder/notizen sort first) goes into
# /data/bilder. Done before Ctrl+A: a click inside a multi-selection keeps the selection; copying everything would
# also paste bilder into itself. Enter opens the folder (the scripted double click never reached the table).
klickauf ftabzeile2
warte 2
taste ctrl-c
warte 3
marke explorer: cd /data/bilder n=
klickauf ftabzeile0
warte 2
taste ret
warteneu explorer: cd /data/bilder n=[0-9]+ || 60
warte 4
marke explorer: paste n=1 rc=
taste ctrl-v
warteneu explorer: paste n=1 rc=[0-9]+ || 60
warte 8
foto 12-eingefuegt
# back to /data: the steps below expect the table of /data
# the transfer window took the focus: click the table before Backspace goes up
klickauf ftab
warte 2
marke explorer: cd /data n=
taste backspace
warteneu explorer: cd /data n=[0-9]+ || 60
warte 4
# --- ALLES AUSWAEHLEN (Punkt 3)
klickauf ftab
warte 2
taste ctrl-a
warte 3
foto 11-auswahl
# --- DAS KONTEXTMENUE
rklickauf ftab
warteauf explorer: menurect || 60
warte 4
foto 13-kontextmenue
taste esc
warte 3
# --- EIGENSCHAFTEN, Alt+Eingabe (Punkt 4)
klickauf ftab
warte 2
taste alt-ret
warte 5
foto 14-eigenschaften
taste esc
warte 3
# --- HIDDEN FILES, Ctrl+H (point 7)
taste ctrl-h
warte 4
foto 15-versteckt
taste ctrl-h
warte 3
taste ctrl-l
warte 4
foto 16-pfadfeld
taste ctrl-l
warte 3
# --- NEU LADEN, F5 (Punkt 7)
taste f5
warte 4
klickauf ftabkopf0
warteauf explorer: view save || 60
warte 3
# --- UMBENENNEN, F2 (Punkt 2)
klickauf ftab
warte 2
taste f2
warte 5
foto 17-umbenennen
taste 9
warte 2
taste ret
warteauf explorer: rename rc=0 || 60
warte 4
# --- RUECKGAENGIG, Strg+Z (Punkt 9)
#
taste ctrl-y
warte 4
foto 18-ende
DREH

# uitrace=yes: the explorer says what it does only under /etc/uitrace (the
# lines below are that report); without it the run was blind (FUI-ALL F-8).
# lang=de: the German key layout (Y and Z swapped) is what `ctrl-y` below relies on
# /data is passed explicitly: a plain launch opens the Start view (no file table), which the clicks below need
bash tools/design/capture.sh "$OUT/lauf" res="$RES" uitrace=yes lang=de \
    extra='nostart wigapp=/bin/explorer,/data' drehbuch="$OUT/dreh.txt" \
    > "$OUT/lauf.log" 2>&1
S="$OUT/lauf/serial.txt"
if [ ! -s "$S" ]; then
    echo "FAIL: no serial output"; tail -20 "$OUT/lauf.log"; exit 1
fi
grep -qa 'wm: hold' "$S" && ok "the window server got as far as 'wm: hold'" \
    || bad "the window server never got as far as 'wm: hold'"
hat "$S" 'explorer: ready' "der Dateimanager ist hochgekommen"

echo "== 5. the mandatory items on the serial line =="

hat "$S" 'explorer: time mtime=[0-9]+' "Punkt 5: die Zeiten werden gelesen"
with_n=$(groesste "$S" 'explorer: time mtime=[0-9]+ with_n=[0-9]+')
total_n=$(grep -aoE 'explorer: time [^ ]+ with_n=[0-9]+ total_n=[0-9]+' "$S" \
      | sort -t= -k3 -n | tail -1 | grep -oE 'total_n=[0-9]+' | grep -oE '[0-9]+')
if [ "${with_n:-0}" -gt 0 ] 2>/dev/null; then
    ok "item 5: $with_n of ${total_n:-?} entries carry a REAL time"
else
    bad "item 5: no entry has a time -- the column still shows '--'"
fi
hat "$S" 'tzoff=[0-9]+' "Punkt 5: der Ortszeitversatz aus /etc/time.conf"

# --- Punkt 11 zur Laufzeit.
hat "$S" 'explorer: modell n=[0-9]+ blob=[0-9]+ ueberlauf=0' \
    "Punkt 11: eingelesen ohne Ueberlauf"

orte=$(groesste "$S" 'explorer: places n=[0-9]+')
[ "${orte:-0}" -ge 4 ] 2>/dev/null \
    && ok "item 6: $orte places in the sidebar" \
    || bad "item 6: only ${orte:-0} places in the sidebar"
hat "$S" 'explorer: crumbs n=[0-9]+' "Punkt 6: die Brosamenleiste ist gebaut"
hat "$S" 'explorer: crumbs n=[0-9]+ field=1' \
    "Punkt 6: Strg+L macht aus der Leiste ein Textfeld"

# --- Punkt 3: die Mehrfachauswahl.
# the key trace carries the selection size right after Ctrl+A; a 'sel n=' line only follows plain clicks
aus=$(groesste "$S" 'explorer: key 1 n=[0-9]+')
[ "${aus:-0}" -ge 2 ] 2>/dev/null \
    && ok "item 3: Ctrl+A selected $aus rows" \
    || bad "item 3: at most ${aus:-0} rows selected -- Ctrl+A does not work"

# --- Punkt 1: die Zwischenablage.
clipn=$(groesste "$S" 'explorer: clip n=[0-9]+')
[ "${clipn:-0}" -ge 1 ] 2>/dev/null \
    && ok "item 1: Ctrl+C put $clipn paths into the clipboard" \
    || bad "item 1: the clipboard stayed empty -- Ctrl+C does not work"
hat "$S" 'explorer: cd /data/bilder n=[0-9]+' "item 1: the double click entered the real target folder /data/bilder"
hat "$S" 'explorer: paste n=1 rc=0' "Punkt 1: Strg+V hat eingefuegt"
if bash tools/mkfsfi/mkfs.sh list "$OUT/lauf/disk.img" 2>/dev/null | awk '{print $1}' | grep -qx '/data/bilder/alpha.txt'; then
    ok "item 1: the pasted file arrived in /data/bilder (guest disk)"
else
    bad "item 1: /data/bilder/alpha.txt is not on the guest disk after Ctrl+V"
fi

hat "$S" 'explorer: dlgrect' "Punkt 2: F2 macht den Umbenennen-Dialog auf"

# --- Punkt 4: Eigenschaften.
hat "$S" 'explorer: (props lines=[0-9]+|taste 288)' \
    "Punkt 4: Alt+Eingabe oeffnet die Eigenschaften"

# --- Punkt 7: die Kuerzel.
hat "$S" 'explorer: key ' "Punkt 7: die Kuerzel kommen im Programm an"
hat "$S" 'explorer: key 304 an=[01]' \
    "Punkt 7: Strg+H schaltet versteckte Dateien"
hat "$S" 'explorer: key 273' "Punkt 7: F2 kommt an"
hat "$S" 'explorer: key 276' "Punkt 7: F5 kommt an"

# --- Punkt 9: rueckgaengig.
hat "$S" 'explorer: (undo|taste 26)' "Punkt 9: Strg+Z meldet sich"

hat "$S" 'explorer: openwith n=[0-9]+' "Punkt 10: die Programmliste ist gelesen"


hat "$S" 'explorer: view load status=[0-9]+ sort=[0-9]+ rev=[0-9]+' "view state: loaded from the store at start"
hat "$S" 'explorer: view save status=0 sort=[0-9]+ rev=[0-9]+ readback=1' "view state: sort change is saved and read back"

# ---------------------------------------------- 6. die Bilder, gemessen
echo "== 6. die Bilder =="
python3 - "$OUT/lauf" <<'PY'
import glob, os, sys
from PIL import Image
for p in sorted(glob.glob(os.path.join(sys.argv[1], "*.ppm"))):
    Image.open(p).convert("RGB").save(p[:-4] + ".png")
PY
n=0
for f in "$OUT/lauf"/*.png; do
    [ -e "$f" ] || continue
    n=$((n+1)); cp "$f" "$SHOTS/"
done
[ "$n" -ge 6 ] && ok "$n Aufnahmen entstanden" || bad "only $n shots"

for f in "$OUT/lauf"/*.png; do
    [ -e "$f" ] || continue
    b=$(basename "$f" .png)
    r=$(python3 tools/alltag/shotcheck.py "$f" "$S" --winat=400,200 2>&1 | head -1)
    cut=$(echo "$r" | grep -oE 'cut [0-9]+' | grep -oE '[0-9]+')
    #
    if [ "${cut:-9}" = "0" ]; then
        ok "image $b: nothing cut off"
    else
        bad "Bild $b: cut=${cut:-?}"
    fi
done

if [ -z "${EXPLORER2_NOMUT:-}" ]; then
echo "== 7. counter-probe: store write removed =="
MT="$OUT/mut-noviewwrite"
mkdir -p "$MT"
tar -C "$ROOT" --exclude=.git -cf - . | tar -C "$MT" -xf -
sed -i 's/last_status = svcosum.store_set(.*/last_status = svcrules.OK/' "$MT/kernel/user/explorer/expview.fi"
if cmp -s "$MT/kernel/user/explorer/expview.fi" "$ROOT/kernel/user/explorer/expview.fi"; then
    bad "mutant noviewwrite: the sed expression changed nothing"
else
    printf 'warteauf explorer: ready || 240\nwarte 8\nklickauf ftabkopf0\nwarteauf explorer: view save || 60\nwarte 3\n' > "$OUT/dreh-mut.txt"
    if (cd "$MT" && DESIGNBUILD="$OUT/build-mut" DESIGNREBUILD=1 bash tools/design/capture.sh "$OUT/mut" res="$RES" uitrace=yes lang=de \
            extra='nostart wigapp=/bin/explorer,/data' drehbuch="$OUT/dreh-mut.txt") > "$OUT/mut.log" 2>&1; then
        grep -qaE 'explorer: view save status=0 sort=[0-9]+ rev=[0-9]+ readback=0' "$OUT/mut/serial.txt" \
            && ok "counter-probe: without the store write the read-back turns red" \
            || bad "counter-probe: the mutant still reads back"
    else
        bad "mutant noviewwrite did not run"; tail -n 8 "$OUT/mut.log"
    fi
fi
rm -rf "$MT"
fi

echo
echo "======================================================="
echo "EXPLORER-2: $pass gut, $fail schlecht"
echo "Bilder:   $SHOTS"
echo "Leitung:  $S"
[ "$fail" -eq 0 ] || exit 1
exit 0
