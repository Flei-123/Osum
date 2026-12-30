#!/usr/bin/env bash
#
# Usage:  bash tools/themestore/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
TMPD=${TS_OUT:-$(mktemp -d)}
mkdir -p "$TMPD"
[ -n "${TS_OUT:-}" ] || trap 'rm -rf "$TMPD"' EXIT

pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
num() { local name=$1 wert=$2 op=$3 want=$4
    if [ -z "${wert:-}" ]; then bad "$name: no number (expected $op $want)"; return; fi
    if [ "$wert" -"$op" "$want" ] 2>/dev/null; then ok "$name: $wert"
    else bad "$name: $wert, erwartet $op $want"; fi
}
same() { if [ "$2" = "$3" ]; then ok "$1: $2"; else bad "$1: '$3' statt '$2'"; fi }
has() { grep -qaF "$2" "$1" && ok "$3" || bad "$3 -- '$2' fehlt"; }

. tools/lib/firnenv.sh
#
if ! command -v qemu-system-x86_64 >/dev/null 2>&1; then
    echo "THEMESTORE: UEBERSPRUNGEN (0 Zusagen geprueft)," \
         "qemu-system-x86_64 ist nicht da"
    exit 77
fi

PRESETS=$(cd assets/themes && ls *.theme | sed 's/\.theme$//')
NPRESET=$(printf '%s\n' $PRESETS | wc -l)
SHOTS=docs/shots/themestore
# The desktop look of every shipped theme as key=value lines, read by the system's own reader.
. tools/themebook/themefield.sh
TT=$(theme_tool) || { bad "themetool does not build"; exit 1; }
LOOK="$TMPD/look"
mkdir -p "$LOOK"
for p in $PRESETS; do "$TT" preset "assets/themes/$p.theme" > "$LOOK/$p"; done
GSHOTS=docs/shots/glas
mkdir -p "$SHOTS"

# ------------------------------------------------------------- 1. bauen
echo "== 1. bauen =="
if bash tools/themestore/build.sh "$TMPD/b0" script='theme where;exit' \
       > "$TMPD/build.log" 2>&1; then
    ok "Kern und Programme gebaut ($(grep -a '^kernel ' "$TMPD/build.log" | head -1))"
    ok "the disk is ready ($(grep -a '^disk ' "$TMPD/build.log" | head -1))"
else
    bad "tools/themestore/build.sh failed"
    tail -20 "$TMPD/build.log"
    exit 1
fi

# --------------------------------------------------- 2. die Vorlagendateien
echo
echo "== 2. the shipped themes as files =="
num "mitgelieferte Vorlagen" "$NPRESET" ge 8
REFUSED=0
for p in $PRESETS; do
    "$TT" check "assets/themes/$p.theme" assets/schemes > /dev/null 2>&1 \
        || { echo "        $p: refused, or its app colours differ from its schemes"; REFUSED=$((REFUSED+1)); }
done
num "every shipped theme is readable and carries the colours of its schemes" "$REFUSED" eq 0
KEYS_BAD=0
KEYS_MISS=0
for p in $PRESETS; do
    while IFS= read -r k; do
        case "$k" in
            name|scheme|dark_scheme|mode|shape|accent|edge|align) ;;
            radius|taskbar_alpha|window_alpha|taskbar_blur) ;;
            *) echo "        $p: unknown key '$k'"; KEYS_BAD=$((KEYS_BAD+1));;
        esac
    done < <(grep -aoE '^[a-z_]+=' "$LOOK/$p" | sed 's/=$//')
    for k in name scheme mode shape edge align radius \
             taskbar_alpha window_alpha taskbar_blur; do
        grep -qaE "^$k=" "$LOOK/$p" || { echo "        $p: '$k' fehlt"
            KEYS_MISS=$((KEYS_MISS+1)); }
    done
done
num "no desktop key outside the known ones" "$KEYS_BAD" eq 0
num "and every required key is in every theme" "$KEYS_MISS" eq 0
NUMBAD=0
for p in $PRESETS; do
    while IFS='=' read -r k v; do
        case "$k" in
            radius) lo=0; hi=24;;
            taskbar_alpha|window_alpha) lo=0; hi=100;;
            taskbar_blur) lo=0; hi=16;;
            *) continue;;
        esac
        case "$v" in
            ''|*[!0-9]*) echo "        $p: $k='$v' ist keine Zahl"
                         NUMBAD=$((NUMBAD+1)); continue;;
        esac
        if [ "$v" -lt "$lo" ] || [ "$v" -gt "$hi" ]; then
            echo "        $p: $k=$v liegt ausserhalb $lo..$hi"
            NUMBAD=$((NUMBAD+1))
        fi
    done < "$LOOK/$p"
done
num "and the four numbers stay in their ranges" "$NUMBAD" eq 0
DIFF=$(printf '%s\n' $PRESETS | while read -r p; do
    grep -aE '^(scheme|mode|shape|accent|edge|align)=' "$LOOK/$p" | tr '\n' ' '; echo; done | sort -u | wc -l)
num "und die zehn sind wirklich verschieden (verschiedene Wertesaetze)" "$DIFF" eq "$NPRESET"
EDGES=$(grep -ah '^edge=' "$LOOK"/* | sort -u | wc -l)
SCHEMES=$(grep -ah '^scheme=' "$LOOK"/* | sort -u | wc -l)
SHAPES=$(grep -ah '^shape=' "$LOOK"/* | sort -u | wc -l)
MODES=$(grep -ah '^mode=' "$LOOK"/* | sort -u | wc -l)
ACCENTS=$(grep -ah '^accent=' "$LOOK"/* | sort -u | wc -l)
num "vier Taskleisten-Kanten kommen vor" "$EDGES" ge 4
num "alle fuenf Schemata kommen vor" "$SCHEMES" ge 5
num "beide Formsaetze kommen vor" "$SHAPES" ge 2
num "beide Modi kommen vor" "$MODES" ge 2
num "und mehrere Akzentfarben" "$ACCENTS" ge 4

echo
echo "== 3. the same contrasts, computed in the system and on the host =="
bash tools/themestore/build.sh "$TMPD/list" script='theme list;exit' \
    > "$TMPD/list.log" 2>&1
L="$TMPD/list/serial.txt"
n=$(grep -a 'theme: presets n=' "$L" | tail -1 | grep -oE '[0-9]+$')
same "das System findet alle mitgelieferten Vorlagen" "$NPRESET" "${n:-0}"
AGREE=0; DISAGREE=0
for p in $PRESETS; do
    line=$(grep -a "theme: preset id=$p " "$L" | tail -1)
    if [ -z "$line" ]; then
        echo "        $p: no line in the guest"; DISAGREE=$((DISAGREE+1)); continue
    fi
    gtxt=$(printf '%s' "$line" | grep -oE ' txt=[0-9]+' | grep -oE '[0-9]+')
    gmin=$(printf '%s' "$line" | grep -oE ' min=[0-9]+' | grep -oE '[0-9]+')
    read -r htxt hmin < <(python3 tools/themestore/model.py pair "assets/themes/$p.theme")
    if [ "$gtxt" = "$htxt" ] && [ "$gmin" = "$hmin" ]; then
        AGREE=$((AGREE+1))
        printf '        %-14s Text auf Grund %s  schlechtestes Paar %s\n' \
            "$p" "$(python3 -c "print('%.2f:1'%($gtxt/100))")" \
            "$(python3 -c "print('%.2f:1'%($gmin/100))")"
    else
        DISAGREE=$((DISAGREE+1))
        echo "        $p: Gast txt=$gtxt min=$gmin, Wirt txt=$htxt min=$hmin"
    fi
done
num "Vorlagen, bei denen Gast und Wirt Ziffer fuer Ziffer gleich rechnen" "$AGREE" eq "$NPRESET"
num "und keine, bei der sie sich unterscheiden" "$DISAGREE" eq 0
bash tools/themestore/build.sh "$TMPD/show" script='theme show mitternacht;exit' \
    > "$TMPD/show.log" 2>&1
S="$TMPD/show/serial.txt"
PN=$(grep -ac 'theme: pair i=' "$S")
num "eine Vorlage meldet alle einundzwanzig Textpaarungen einzeln" "$PN" eq 21
PD=0
while read -r i fg bg r; do
    hr=$(python3 tools/themestore/model.py onepair "assets/themes/mitternacht.theme" "$fg" "$bg")
    [ "$r" = "$hr" ] || { echo "        Paar $i $fg/$bg: Gast $r, Wirt $hr"; PD=$((PD+1)); }
done < <(grep -a 'theme: pair i=' "$S" | sed -E 's/.*i=([0-9]+) fg=([a-z-]+) bg=([a-z-]+) r=([0-9]+).*/\1 \2 \3 \4/')
num "und jede der siebzehn stimmt mit dem Modell ueberein" "$PD" eq 0

echo
echo "== 4. no template below its bar -- and the control =="
LOW=0; UNDER=0
for p in $PRESETS; do
    line=$(grep -a "theme: preset id=$p " "$L" | tail -1)
    gmin=$(printf '%s' "$line" | grep -oE ' min=[0-9]+' | grep -oE '[0-9]+')
    gbar=$(printf '%s' "$line" | grep -oE ' bar=[0-9]+' | grep -oE '[0-9]+')
    glow=$(printf '%s' "$line" | grep -oE ' low=[0-9]+' | grep -oE '[0-9]+')
    [ "${glow:-1}" = 0 ] || LOW=$((LOW+1))
    [ "${gmin:-0}" -ge "${gbar:-450}" ] || UNDER=$((UNDER+1))
done
num "Vorlagen, die als 'geringer Kontrast' gekennzeichnet sind" "$LOW" eq 0
num "Vorlagen unter ihrer eigenen Latte" "$UNDER" eq 0
HIGHBAR=$(grep -a "theme: preset id=kontrast " "$L" | tail -1 | grep -oE ' bar=[0-9]+' | grep -oE '[0-9]+')
same "und ein Schema mit contrast=high wird gegen 7:1 gemessen" "700" "${HIGHBAR:-}"
mkdir -p "$TMPD/lowdir"
cat > "$TMPD/flat.scheme" <<'EOF'
# flat.scheme -- NOT A SCHEME ANYBODY SHOULD USE. It exists so that the
# counter-check of this round has something to fail on: every neutral
# step is a middle grey, so text on surface lands far under 4.5:1.
name=Flat Grey
mode=light
contrast=normal
neutral0=9a9a9a
neutral50=989898
neutral100=969696
neutral200=949494
neutral300=929292
neutral400=8e8e8e
neutral500=8a8a8a
neutral600=868686
neutral700=828282
neutral800=7e7e7e
neutral900=7a7a7a
neutral950=767676
neutral1000=707070
accent=888888
danger=8b3030
warning=8b6a30
success=30703f
EOF
cat > "$TMPD/lowdir/grau" <<'EOF'
name=Grau in Grau
scheme=flat
mode=light
shape=modern
accent=
edge=bottom
align=left
EOF
bash tools/themestore/build.sh "$TMPD/low" script='theme list;exit' \
    xscheme="$TMPD/flat.scheme" localdir="$TMPD/lowdir" > "$TMPD/low.log" 2>&1
LW="$TMPD/low/serial.txt"
gl=$(grep -a 'theme: preset id=grau-in-grau ' "$LW" | tail -1)
glow=$(printf '%s' "$gl" | grep -oE ' low=[0-9]+' | grep -oE '[0-9]+')
gmin=$(printf '%s' "$gl" | grep -oE ' min=[0-9]+' | grep -oE '[0-9]+')
same "GEGENPROBE: die schlechte Vorlage wird als geringer Kontrast gemeldet" "1" "${glow:-}"
num "und ihr schlechtestes Paar liegt wirklich unter 4,5:1" "${gmin:-9999}" lt 450
has "$LW" "LOW CONTRAST" "und das Wort steht in der Ausgabe, nicht nur in einer Zahl"
read -r ftxt fmin < <(python3 tools/themestore/model.py pairscheme "$TMPD/flat.scheme" light "")
same "und der Wirt rechnet dieselbe Zahl" "$fmin" "${gmin:-}"

# --------------------------------------------------------- 5. anwenden
echo
echo "== 5. apply: one call, two files, and the next start shows it =="
bash tools/themestore/build.sh "$TMPD/ap" script='theme apply studio;exit' \
    keep=yes > "$TMPD/ap.log" 2>&1
A="$TMPD/ap/serial.txt"
has "$A" "theme: applied studio" "der Aufruf meldet die Vorlage"
bash tools/mkfsfi/mkfs.sh cat "$TMPD/ap/disk.img" /etc/theme.conf \
    > "$TMPD/theme.conf" 2>/dev/null
bash tools/mkfsfi/mkfs.sh cat "$TMPD/ap/disk.img" /etc/taskbar.conf \
    > "$TMPD/taskbar.conf" 2>/dev/null
same "und /etc/theme.conf traegt das Schema der Vorlage" "midnight" \
    "$(grep -a '^scheme=' "$TMPD/theme.conf" | cut -d= -f2)"
same "den Modus" "dark" "$(grep -a '^mode=' "$TMPD/theme.conf" | cut -d= -f2)"
same "den Formsatz" "osum" "$(grep -a '^shape=' "$TMPD/theme.conf" | cut -d= -f2)"
same "die Akzentfarbe" "0891b2" "$(grep -a '^accent=' "$TMPD/theme.conf" | cut -d= -f2)"
same "und /etc/taskbar.conf die Kante" "left" \
    "$(grep -a '^edge=' "$TMPD/taskbar.conf" | cut -d= -f2)"
same "und die Ausrichtung" "center" \
    "$(grep -a '^align=' "$TMPD/taskbar.conf" | cut -d= -f2)"
same "und die Hoehe der Leiste ist NICHT angefasst worden" "28" \
    "$(grep -a '^height=' "$TMPD/taskbar.conf" | cut -d= -f2)"
same "und ontop auch nicht" "1" \
    "$(grep -a '^ontop=' "$TMPD/taskbar.conf" | cut -d= -f2)"

echo
echo "== 6. a custom template: save, output, read in, restart =="
bash tools/themestore/build.sh "$TMPD/save" keep=yes \
    script='theme apply terminal;theme save meins Meins;theme export meins /meins.otheme;theme list;exit' \
    > "$TMPD/save.log" 2>&1
SV="$TMPD/save/serial.txt"
has "$SV" "theme: saved meins" "die laufende Erscheinung ist als eigene Vorlage gesichert"
has "$SV" "theme: exported meins" "und in eine Datei ausgegeben"
bash tools/mkfsfi/mkfs.sh cat "$TMPD/save/disk.img" /meins.otheme \
    > "$TMPD/meins.otheme" 2>/dev/null
num "die ausgegebene Datei hat Inhalt" "$(stat -c%s "$TMPD/meins.otheme" 2>/dev/null || echo 0)" gt 40
"$TT" preset "$TMPD/meins.otheme" > "$TMPD/meins.look" 2>/dev/null
num "and the system's reader accepts it" "$(grep -ac '=' "$TMPD/meins.look")" ge 8
same "sie traegt das Schema der laufenden Erscheinung" "night" \
    "$(grep -a '^scheme=' "$TMPD/meins.look" | cut -d= -f2)"
same "und die Kante der laufenden Leiste" "top" \
    "$(grep -a '^edge=' "$TMPD/meins.look" | cut -d= -f2)"
BIN=$({ grep -acP '[\x00-\x08\x0e-\x1f]' "$TMPD/meins.otheme" 2>/dev/null || true; } | head -1)
num "und kein einziges Steuerzeichen -- kein Binaerformat" "$BIN" eq 0
# an upgrade: the folder the old store saved into holds a preset of the old format, without a suffix
mkdir -p "$TMPD/restore"
printf 'name=Old Saved\nscheme=night\nmode=dark\nshape=classic\naccent=ff8800\nedge=left\nalign=center\nradius=6\n' \
    > "$TMPD/restore/oldsaved"
bash tools/themestore/build.sh "$TMPD/rest" localdir="$TMPD/restore" keep=yes \
    script='theme list;theme apply old-saved;exit' > "$TMPD/rest.log" 2>&1
R="$TMPD/rest/serial.txt"
has "$R" "theme: preset id=old-saved" "a preset saved before the upgrade is still there"
same "and belongs to the user now" "local" \
    "$(grep -a 'theme: preset id=old-saved ' "$R" | tail -1 | grep -oE ' origin=[a-z]+' | cut -d= -f2)"
has "$R" "theme: applied old-saved" "and it can be applied"
bash tools/mkfsfi/mkfs.sh cat "$TMPD/rest/disk.img" /etc/themes.local/oldsaved > "$TMPD/oldsaved.after" 2>/dev/null
same "the old file is left as it was" "$(md5sum < "$TMPD/restore/oldsaved")" "$(md5sum < "$TMPD/oldsaved.after")"
bash tools/mkfsfi/mkfs.sh cat "$TMPD/rest/disk.img" /etc/taskbar.conf > "$TMPD/rest.bar" 2>/dev/null
same "its taskbar edge arrived" "left" "$(grep -a '^edge=' "$TMPD/rest.bar" | cut -d= -f2)"
n2=$(grep -a 'theme: presets n=' "$R" | head -1 | grep -oE '[0-9]+$')
same "der Laden hat jetzt eine Vorlage mehr" "$((NPRESET+1))" "${n2:-0}"
# revert: the second apply is undone, the look of the first one is back
bash tools/themestore/build.sh "$TMPD/rv" keep=yes \
    script='theme apply studio;theme apply tafel;theme revert;exit' > "$TMPD/rv.log" 2>&1
has "$TMPD/rv/serial.txt" "theme: reverted" "the last apply can be undone"
bash tools/mkfsfi/mkfs.sh cat "$TMPD/rv/disk.img" /etc/theme.conf > "$TMPD/rv.conf" 2>/dev/null
bash tools/mkfsfi/mkfs.sh cat "$TMPD/rv/disk.img" /etc/taskbar.conf > "$TMPD/rv.bar" 2>/dev/null
same "revert brings the scheme back" "midnight" "$(grep -a '^scheme=' "$TMPD/rv.conf" | cut -d= -f2)"
same "and the taskbar edge" "left" "$(grep -a '^edge=' "$TMPD/rv.bar" | cut -d= -f2)"
bash tools/themestore/build.sh "$TMPD/imp" xfile="/fremd.otheme=$TMPD/meins.otheme" \
    script='theme import /fremd.otheme fremd;theme list;exit' > "$TMPD/imp.log" 2>&1
I="$TMPD/imp/serial.txt"
has "$I" "theme: imported meins" "a theme from outside can be imported, under its name"
same "und liegt danach im eigenen Ablageort" "local" \
    "$(grep -a 'theme: preset id=meins ' "$I" | tail -1 | grep -oE ' origin=[a-z]+' | cut -d= -f2)"

# ------------------------------------------------------------- 7. das Konto
echo
echo "== 7. the account is a convenience, never a condition =="
bash tools/themestore/build.sh "$TMPD/acc" \
    script='theme where;theme apply papier;theme save meins Meins;theme link;theme restore;theme list;exit' \
    > "$TMPD/acc.log" 2>&1
AC="$TMPD/acc/serial.txt"
same "MIT Konto: der Ablageort wird gefunden" "1" \
    "$(grep -a 'theme: account have=' "$AC" | tail -1 | grep -oE 'have=[0-9]' | cut -d= -f2)"
has "$AC" "/users/root/config/themes/" "und er liegt unter dem Heim des Kontos"
same "verknuepfen kopiert die eigene Vorlage hinein" "1" \
    "$(grep -a 'theme: linked n=' "$AC" | tail -1 | grep -oE '[0-9]+$')"
num "und wiederherstellen holt sie zurueck" \
    "$(grep -a 'theme: restored n=' "$AC" | tail -1 | grep -oE '[0-9]+$')" ge 1
bash tools/themestore/build.sh "$TMPD/noacc" account=no \
    script='theme where;theme list;theme apply tafel;theme save meins Meins;theme export tafel /x.otheme;theme link;theme list;exit' \
    keep=yes > "$TMPD/noacc.log" 2>&1
NA="$TMPD/noacc/serial.txt"
same "OHNE Konto: es gibt keinen Konto-Ablageort" "0" \
    "$(grep -a 'theme: account have=' "$NA" | tail -1 | grep -oE 'have=[0-9]' | cut -d= -f2)"
has "$NA" "theme: no account -- nothing to do" "und 'verknuepfen' sagt das, statt zu scheitern"
has "$NA" "theme: applied tafel" "OHNE Konto laesst sich eine Vorlage anwenden"
has "$NA" "theme: exported tafel" "OHNE Konto laesst sich ausgeben"
# No passwd entry means no HOME, and fui.themeio keeps the user's themes under it: there is no place to
# save to. Installed systems always have the entry; the command has to say that it could not.
has "$NA" "theme: save failed" "without a home folder, saving is refused in words"
nn=$(grep -a 'theme: presets n=' "$NA" | tail -1 | grep -oE '[0-9]+$')
num "und der Laden hat ohne Konto genauso viele Vorlagen" "${nn:-0}" ge "$NPRESET"
bash tools/mkfsfi/mkfs.sh cat "$TMPD/noacc/disk.img" /x.otheme > "$TMPD/x.otheme" 2>/dev/null
"$TT" preset "$TMPD/x.otheme" > "$TMPD/x.look" 2>/dev/null
XK=0
while IFS= read -r k; do
    case "$k" in
        name|scheme|dark_scheme|mode|shape|accent|edge|align) ;;
        radius|taskbar_alpha|window_alpha|taskbar_blur) ;;
        *) XK=$((XK+1));;
    esac
done < <(grep -aoE '^[a-z_]+=' "$TMPD/x.look" | sed 's/=$//')
num "in an exported theme no desktop key is unknown" "$XK" eq 0
num "und kein Pfad, kein Befehl, kein Kennwort" \
    "$(grep -acE '(/bin/|/etc/|passwd|token|key=|http)' "$TMPD/x.otheme" || true)" eq 0
# hostile and damaged files, each refused as a whole
{ echo 'command = sh'; cat "$TMPD/meins.otheme"; } | sed -E '1{h;d}; /^format/{p;g}' > "$TMPD/h-key.otheme"
{ cat "$TMPD/meins.otheme"; echo 'command = /bin/sh'; } > "$TMPD/h-path.otheme"
{ cat "$TMPD/meins.otheme"; printf 'note = \001\002\n'; } > "$TMPD/h-ctrl.otheme"
{ cat "$TMPD/meins.otheme"; head -c 20000 /dev/zero | tr '\0' '#'; echo; } > "$TMPD/h-huge.otheme"
for h in key path ctrl huge; do
    bash tools/themestore/build.sh "$TMPD/h-$h" xfile="/h.otheme=$TMPD/h-$h.otheme" \
        script='theme import /h.otheme evil;theme list;exit' > "$TMPD/h-$h.log" 2>&1
    has "$TMPD/h-$h/serial.txt" "theme: import failed" "hostile file ($h) is refused"
    same "and the store is unchanged ($h)" "$NPRESET" \
        "$(grep -a 'theme: presets n=' "$TMPD/h-$h/serial.txt" | tail -1 | grep -oE '[0-9]+$')"
done

# the old format has no strict key list: an unknown key is left behind, it never reaches the stored theme
printf 'name=Smuggled\nscheme=night\nmode=dark\ncommand=/bin/sh\n' > "$TMPD/old-extra.preset"
bash tools/themestore/build.sh "$TMPD/oe" xfile="/old.preset=$TMPD/old-extra.preset" keep=yes \
    script='theme import /old.preset old;exit' > "$TMPD/oe.log" 2>&1
bash tools/mkfsfi/mkfs.sh cat "$TMPD/oe/disk.img" /users/root/.config/fui/themes/smuggled.theme \
    > "$TMPD/smuggled.theme" 2>/dev/null
num "an old preset with a foreign key is imported" "$(grep -ac '^scheme = night' "$TMPD/smuggled.theme")" eq 1
num "and the foreign key is not in the stored theme" \
    "$(grep -acE 'command|/bin/sh' "$TMPD/smuggled.theme" || true)" eq 0

echo "== 8. the Appearance page fits the window -- all pages =="
bash tools/themestore/build.sh "$TMPD/set" extra='einst' uitrace=yes keep=yes \
    > "$TMPD/set.log" 2>&1
SE="$TMPD/set/serial.txt"
WH=$(grep -ao 'name=win x=[0-9]* y=[0-9]* w=[0-9]* h=[0-9]*' "$SE" | tail -1 \
     | grep -oE 'h=[0-9]+' | cut -d= -f2)
num "das Fenster ist so hoch wie der Arbeitsbereich zulaesst" "${WH:-0}" ge 560
INNER=$((${WH:-566} - 24))
CLIENT_H=${WH:-566}
#
VKLICK=$(python3 - "$SE" locale/de/messages <<'PYV'
import re, sys
txt = open(sys.argv[1], 'rb').read().decode('latin1')
soll = []
for raw in open(sys.argv[2], 'rb').read().decode('utf-8').splitlines():
    if raw.startswith('settings.tabs'):
        soll = soll + raw.split('=', 1)[1].strip().split('\\n')
ziel = soll.index('Vorlagen') if 'Vorlagen' in soll else 7
for m in re.finditer(r'wlib: tab i=(\d+) x=\d+ y=\d+ w=(\d+) h=(\d+) '
                     r'ax=(\d+) ay=(\d+)', txt):
    if int(m.group(1)) == ziel:
        print('%d,%d' % (int(m.group(4)) + int(m.group(2)) // 2,
                         int(m.group(5)) + int(m.group(3)) // 2))
        raise SystemExit
print('548,41')
PYV
)
echo "        Reiter 'Vorlagen' wird bei $VKLICK angeklickt"
bash tools/themestore/build.sh "$TMPD/setv" extra='einst' uitrace=yes keep=yes \
    click=$VKLICK click=$VKLICK > "$TMPD/setv.log" 2>&1
SEV="$TMPD/setv/serial.txt"
NR=$({ grep -ac 'settings: rect name=w[a-z][a-z] ' "$SE" "$SEV" || true; } \
     | cut -d: -f2 | awk '{n=n+$1} END {print n+0}')
num "gemeldete Rechtecke beider Seiten (vor dieser Runde waren es fuenf)" "${NR:-0}" ge 25
# ------------------------------- GLASS ROUND (fix-r3-2): NO SILENT FILTER
#
GEPRUEFT=$(python3 - "$SE" "$SEV" <<'PYX'
import re, sys
n = 0
for path in sys.argv[1:]:
    txt = open(path, 'rb').read().decode('latin1')
    for m in re.finditer(
            r'settings: rect name=(\w+) x=\d+ y=\d+ w=\d+ h=\d+', txt):
        if m.group(1) != 'win':
            n += 1
print(n)
PYX
)
num "gemessene Rechtecke beider Seiten, ohne jeden Namensfilter" \
    "${GEPRUEFT:-0}" ge 88
OVER=$(python3 - "$INNER" "$SE" "$SEV" <<'PYX'
import re, sys
inner = int(sys.argv[1])
n = 0
for path in sys.argv[2:]:
    txt = open(path, 'rb').read().decode('latin1')
    for m in re.finditer(
            r'settings: rect name=(\w+) x=(\d+) y=(\d+) w=(\d+) h=(\d+)', txt):
        if m.group(1) == 'win':
            continue
        y, h = int(m.group(3)), int(m.group(5))
        if y + h > inner:
            print("        outside: %s in %s ends at %d, the window is %d high"
                  % (m.group(1), path.split('/')[-2], y + h, inner), file=sys.stderr)
            n += 1
print(n)
PYX
)
num "Widgets, die aus ihrem Fenster ragen (Runde LOOK: 132 Bildpunkte fehlten)" "$OVER" eq 0
# ---------------------------------------- RUNDE GLAS (nachtrag): DIE WAAGERECHTE
#
WBR=$(grep -ao 'name=win x=[0-9]* y=[0-9]* w=[0-9]*' "$SE" | tail -1 \
      | grep -oE 'w=[0-9]+' | cut -d= -f2)
IWIN=$(( ${WBR:-760} - 4 ))
HOVER=$(python3 - "$IWIN" "$SE" "$SEV" <<'PYX'
import re, sys
innen = int(sys.argv[1])
RE = re.compile(r'settings: rect name=(\w+) x=(\d+) y=(\d+) w=(\d+) h=(\d+)')
n = 0
for path in sys.argv[2:]:
    txt = open(path, 'rb').read().decode('latin1')
    karten = {}
    rects = []
    for m in RE.finditer(txt):
        r = (m.group(1), int(m.group(2)), int(m.group(3)),
             int(m.group(4)), int(m.group(5)))
        if r[0] in ('kartel', 'karter'):
            karten[r[0]] = r
        if r[0] != 'win':
            rects.append(r)
    for (nm, x, y, w, h) in rects:
        if x + w > innen:
            print("        width: %s in %s ends at %d, the window is %d "
                  "breit" % (nm, path.split('/')[-2], x + w, innen),
                  file=sys.stderr)
            n += 1
        mx, my = x + w // 2, y + h // 2
        for k in karten.values():
            if k[1] == x and k[2] == y and k[3] == w and k[4] == h:
                continue
            if not (k[1] <= mx < k[1] + k[3] and k[2] <= my < k[2] + k[4]):
                continue
            if x < k[1] or x + w > k[1] + k[3]:
                print("        card: %s in %s lies at %d..%d, the card %s "
                      "bei %d..%d" % (nm, path.split('/')[-2], x, x + w, k[0],
                                      k[1], k[1] + k[3]), file=sys.stderr)
                n += 1
print(n)
PYX
)
num "Widgets, die ueber die Fensterbreite oder ueber ihre Karte hinausragen" \
    "$HOVER" eq 0
KARTEN=$({ grep -ac 'settings: rect name=kart' "$SE" || true; })
num "und die Karten melden ihr Rechteck selbst" "${KARTEN:-0}" ge 2
TABS=$(grep -aoc 'wlib: tab i=' "$SE" || true)
num "die Reiterleiste meldet ihre Reiter" "$TABS" ge 8
TABOUT=$(python3 - "$SE" <<'PY'
import re, sys
txt = open(sys.argv[1], 'rb').read().decode('latin1')
w = re.findall(r'settings: rect name=waa x=(\d+) y=\d+ w=(\d+)', txt)
if not w:
    print(0); raise SystemExit
bx, bw = int(w[-1][0]), int(w[-1][1])
n = 0
for m in re.finditer(r'wlib: tab i=(\d+) x=(\d+) y=\d+ w=(\d+)', txt):
    if int(m.group(2)) + int(m.group(3)) > bx + bw:
        n += 1
print(n)
PY
)
num "und kein Reiter wird ausserhalb der Leiste gemalt" "$TABOUT" eq 0
#
TABNAME=$(python3 - "$SE" locale/de/messages <<'PY'
import re, sys
txt = open(sys.argv[1], 'rb').read().decode('latin1')
soll = []
for raw in open(sys.argv[2], 'rb').read().decode('utf-8').splitlines():
    if raw.startswith('settings.tabs'):
        soll = soll + raw.split('=', 1)[1].strip().split('\\n')
    elif re.match(r'settings\.page\.[^=]*\.title\s*=', raw):
        soll.append(raw.split('=', 1)[1].strip())
if not soll:
    print('NO LANGUAGE FILE'); raise SystemExit
ist = {}
for m in re.finditer(r'wlib: tab i=(\d+) .* nq=(\d+) nv=(\d+) t=(.*)', txt):
    ist[int(m.group(1))] = (m.group(4).encode('latin1').decode('utf-8',
                                                               'replace'),
                            int(m.group(2)), int(m.group(3)))
schlecht = []
for i in sorted(ist):
    if ist[i][0] not in soll:
        schlecht.append("%d meldet '%s', not in the language file" % (i, ist[i][0]))
print(len(schlecht), ';'.join(schlecht[:4]) if schlecht else '')
PY
)
num "jeder Reiter meldet den Namen, der in der Sprachdatei steht ($TABNAME)" \
    "$(printf '%s' "$TABNAME" | cut -d' ' -f1)" eq 0
#
STRICH=$(python3 - "$SE" "$TMPD/set/desktop.png" <<'PY'
import re, sys
from PIL import Image
txt = open(sys.argv[1], 'rb').read().decode('latin1')
tabs = {}
for m in re.finditer(r'wlib: tab i=(\d+) x=\d+ y=\d+ w=(\d+) h=(\d+)'
                     r' ax=(\d+) ay=(\d+)', txt):
    tabs[int(m.group(1))] = (int(m.group(4)), int(m.group(5)),
                             int(m.group(2)), int(m.group(3)))
if not tabs:
    print('999 no tab row'); raise SystemExit
unten = max(t[1] + t[3] for t in tabs.values())
im = Image.open(sys.argv[2]).convert('RGB')
betroffen = []
for i, (tx, ty, tw, th) in sorted(tabs.items()):
    n = 0
    for y in range(unten - 3, unten):
        for x in range(tx, tx + tw):
            p = im.getpixel((x, y))
            if p[2] > p[0] + 60 and p[2] > 110:
                n += 1
    if n > 2:
        betroffen.append('%d:%d' % (i, n))
print(len(betroffen), 'tab with accent in the bottom rows',
      ','.join(betroffen[:6]))
PY
)
num "hoechstens EIN Reiter traegt Akzentfarbe an seiner Unterkante ($STRICH)" \
    "$(printf '%s' "$STRICH" | cut -d' ' -f1)" le 1

# --------------------------------------------------------- 9. die Bilder
echo
echo "== 9. one image per template =="
SHOTN=0
#
for p in $PRESETS; do
    bash tools/themestore/build.sh "$TMPD/s-$p" preset="$p" extra='einst' \
        uitrace=yes keep=yes > "$TMPD/s-$p.log" 2>&1
    if [ -s "$TMPD/s-$p/desktop.png" ]; then
        cp "$TMPD/s-$p/desktop.png" "$SHOTS/$p.png"
        SHOTN=$((SHOTN+1))
    else
        echo "        $p: no image"
    fi
done
num "Bildschirmfotos nach $SHOTS" "$SHOTN" eq "$NPRESET"
cp "$TMPD/set/desktop.png" "$SHOTS/settings-darstellung.png" 2>/dev/null
cp "$TMPD/setv/desktop.png" "$SHOTS/settings-vorlagen.png" 2>/dev/null
[ -s "$SHOTS/settings-vorlagen.png" ] \
    && ok "and the Templates page with the ten tiles" \
    || bad "the Templates page was not captured"
TL=$(grep -a 'settings: tiles n=' "$TMPD/setv/serial.txt" | tail -1 | grep -oE 'shown=[0-9]+' | cut -d= -f2)
num "und sie zeigt zehn Kacheln" "${TL:-0}" eq 10
TDIFF=$(python3 - "$TMPD/setv/serial.txt" <<'PY'
import re, sys
txt = open(sys.argv[1], 'rb').read().decode('latin1')
bg = set()
for m in re.finditer(r'settings: preset i=\d+ id=(\S+) min=\d+ low=\d+ bg=(\d+)', txt):
    bg.add(m.group(2))
print(len(bg))
PY
)
num "und die Kacheln haben verschiedene Flaechenfarben (nicht die des laufenden Satzes)" \
    "$TDIFF" ge 4
#
KACHR=$(grep -aoE 'wlib: radius role=[0-9]+ r=[0-9]+ typ=(kachel|tile)' \
        "$TMPD/setv/serial.txt" | tail -1 | grep -oE 'r=[0-9]+' | cut -d= -f2)
KACHELN=$(python3 - "$TMPD/setv/serial.txt" <<'PY'
import re, sys
txt = open(sys.argv[1], 'rb').read().decode('latin1')
cut = txt.rfind('settings: rect name=waa ')
tail = txt[cut:] if cut >= 0 else txt
win = re.findall(r'settings: rect name=win x=\d+ y=\d+ w=\d+ h=\d+ ax=(\d+) ay=(\d+)', txt)
ox, oy = (int(win[-1][0]), int(win[-1][1])) if win else (22, 25)
seen = set()
for m in re.finditer(r'wlib: kachelbalken x=\d+ y=\d+ w=\d+ h=\d+'
                     r' kx=(\d+) ky=(\d+) kw=(\d+) kh=(\d+)', tail):
    k = tuple(int(v) for v in m.groups())
    if k not in seen:
        seen.add(k)
        print(k[0] + ox, k[1] + oy, k[2], k[3])
PY
)
KN=$(printf '%s\n' "$KACHELN" | grep -c .)
# r1588: the Vorlagen page shows ONE preview tile (chooser + `wlib: kachelbalken` lines carry its rectangle); it was ten tiles before
num "die Vorschaukachel meldet ihr Rechteck" "$KN" ge 1
KBAD=0; KTIEF=0
[ -s "$SHOTS/settings-vorlagen.png" ] || { KBAD=99; KTIEF=99; }
while read -r kx ky kw kh; do
    [ -n "$kx" ] || continue
    [ -s "$SHOTS/settings-vorlagen.png" ] || continue
    O=$(python3 tools/themestore/glascheck.py kachel \
        "$SHOTS/settings-vorlagen.png" "$kx" "$ky" "$kw" "$kh" \
        "${KACHR:-12}" 2>&1 | tail -1)
    f=$(printf '%s' "$O" | grep -oE 'fremd=[0-9]+' | cut -d= -f2)
    t=$(printf '%s' "$O" | grep -oE 'tiefe=[0-9]+' | cut -d= -f2)
    [ "${f:-9}" = 0 ] || { KBAD=$((KBAD+1)); echo "        $ky: $O"; }
    [ "${t:-0}" -gt 0 ] || KTIEF=$((KTIEF+1))
done <<EOF
$KACHELN
EOF
num "keine Kachel malt etwas ausserhalb ihrer Rundung" "$KBAD" eq 0
num "und jede der Kacheln ist wirklich rund (tiefe > 0)" "$KTIEF" eq 0
#
BALK=$(python3 - "$TMPD/setv/serial.txt" <<'PYB'
import re, sys
txt = open(sys.argv[1], 'rb').read().decode('latin1')
schnitt = txt.rfind("settings: rect name=waa ")
schwanz = txt[schnitt:] if schnitt >= 0 else txt
n = 0
schlecht = 0
for m in re.finditer(r"wlib: kachelbalken x=(\d+) y=(\d+) w=(\d+) h=(\d+)"
                     r" kx=(\d+) ky=(\d+) kw=(\d+) kh=(\d+) ein=(\d+)",
                     schwanz):
    x, y, w, h, kx, ky, kw, kh, ein = (int(v) for v in m.groups())
    n += 1
    if (x < kx + ein or x + w > kx + kw - ein
            or y < ky + 4 or y + h > ky + kh - 4):
        schlecht += 1
        print("        bar %d,%d %dx%d cuts the tile %d,%d %dx%d "
              "(ein=%d)" % (x, y, w, h, kx, ky, kw, kh, ein))
print("%d %d" % (n, schlecht))
PYB
)
printf '%s\n' "$BALK" | grep -a 'schneidet' || true
BALKZ=$(printf '%s\n' "$BALK" | tail -1)
num "die Vorschaukachel meldet ihre Balkenrechtecke" \
    "${BALKZ%% *}" ge 2
num "und kein Balken schneidet den Rahmen seiner Kachel" \
    "${BALKZ##* }" eq 0
BGEG=$(printf 'wlib: kachelbalken x=300 y=104 w=5 h=24 kx=12 ky=100 kw=293 kh=32 ein=12\n' \
       | python3 -c '
import re, sys
n = s = 0
for m in re.finditer(r"wlib: kachelbalken x=(\d+) y=(\d+) w=(\d+) h=(\d+)"
                     r" kx=(\d+) ky=(\d+) kw=(\d+) kh=(\d+) ein=(\d+)",
                     sys.stdin.read()):
    x, y, w, h, kx, ky, kw, kh, ein = (int(v) for v in m.groups())
    n += 1
    if (x < kx + ein or x + w > kx + kw - ein
            or y < ky + 4 or y + h > ky + kh - 4):
        s += 1
print(s)')
num "GEGENPROBE: ein Balken auf der Kachelkante wird gefunden" "$BGEG" eq 1

# ------------------------------------------------- 10. die Bilder MESSEN
echo
echo "== 10. the images are measured, not looked at =="
WX=$(grep -ao 'name=win x=[0-9]*' "$SE" | tail -1 | cut -d= -f3)
WY=$(grep -ao 'name=win x=[0-9]* y=[0-9]*' "$SE" | tail -1 | grep -oE 'y=[0-9]+' | cut -d= -f2)
WW=$(grep -ao 'name=win x=[0-9]* y=[0-9]* w=[0-9]*' "$SE" | tail -1 | grep -oE 'w=[0-9]+' | cut -d= -f2)
WAX=$(grep -aoE 'name=win x=[0-9]+ y=[0-9]+ w=[0-9]+ h=[0-9]+ ax=[0-9]+' "$SE" | tail -1 | grep -oE 'ax=[0-9]+' | cut -d= -f2)
WAY=$(grep -aoE 'name=win x=[0-9]+ y=[0-9]+ w=[0-9]+ h=[0-9]+ ax=[0-9]+ ay=[0-9]+' "$SE" | tail -1 | grep -oE 'ay=[0-9]+' | cut -d= -f2)
IX=${WAX:-$(( ${WX:-50} + 2 ))}; IY=${WAY:-$(( ${WY:-3} + 22 ))}
IW=${WW:-700}
for pair in "set:Darstellung" "setv:Vorlagen"; do
    d=${pair%%:*}; nm=${pair##*:}
    out=$(python3 tools/themestore/shotcheck.py "$TMPD/$d/desktop.ppm" \
          "$TMPD/$d/serial.txt" "--window=$IX,$IY,$IW,$CLIENT_H" 2>&1)
    e=$(printf '%s' "$out" | grep -oE 'empty [0-9]+' | grep -oE '[0-9]+')
    c=$(printf '%s' "$out" | grep -oE 'cut [0-9]+' | grep -oE '[0-9]+')
    o=$(printf '%s' "$out" | grep -oE 'overlapping [0-9]+' | grep -oE '[0-9]+')
    t=$(printf '%s' "$out" | grep -oE 'measured [0-9]+' | grep -oE '[0-9]+')
    num "Seite $nm: gemessene Beschriftungen" "${t:-0}" ge 12
    num "Seite $nm: leere Beschriftungen" "${e:-1}" eq 0
    gk=$(printf '%s' "$out" | grep -oE 'gekuerzt [0-9]+' | grep -oE '[0-9]+')
    #
    gr=$(printf '%s' "$out" | grep -oE 'reiterkurz [0-9]+' | grep -oE '[0-9]+')
    gf=$(printf '%s' "$out" | grep -oE 'fliesskurz [0-9]+' | grep -oE '[0-9]+')
    echo "        Seite $nm: gekuerzte Beschriftungen: ${gk:-0} (Reiter ${gr:-?}, Fliesstext ${gf:-?})"
    num "Seite $nm: gekuerzter Fliesstext" "${gf:-99}" eq 0
    num "Seite $nm: gekuerzte Reiter" "${gr:-99}" le 2
    num "Seite $nm: abgeschnittene (still gekuerzte eingerechnet)" "${c:-1}" eq 0
    num "Seite $nm: ueberlappende" "${o:-1}" eq 0
    [ "${e:-1}" = 0 ] && [ "${c:-1}" = 0 ] && [ "${o:-1}" = 0 ] || \
        printf '%s\n' "$out" | sed 's/^/        /' | head -12
done
#
TABNV=$(python3 - locale/de/messages "$SE" kernel/user/settings.d/settings.pagemap <<'PY'
import re, sys
msgs = {}
for zeile in open(sys.argv[1], 'rb').read().decode('utf-8').splitlines():
    if ' = ' in zeile:
        k, v = zeile.split(' = ', 1)
        msgs[k] = v
want = []
for zeile in open(sys.argv[3], 'rb').read().decode('utf-8').splitlines():
    f = zeile.split()
    if len(f) == 3 and f[0] == 'page':
        slug = f[2][len('settings://'):].replace('/', '-')
        want.append(msgs.get('settings.page.%s.title' % slug, ''))
if not want:
    print(99)
    raise SystemExit
txt = open(sys.argv[2], 'rb').read().decode('utf-8', 'replace')
ist = {}
for m in re.finditer(r'wlib: tab i=(\d+) .* nq=(\d+) nv=(\d+) t=', txt):
    ist[int(m.group(1))] = (int(m.group(2)), int(m.group(3)))
n = 0
if len(ist) > len(want) or len(ist) < 8:
    print("        %d tabs reported, %d in the language file"
          % (len(ist), len(want)), file=sys.stderr)
    n += 1
for i, w in enumerate(want):
    if i in ist and ist[i][1] != len(w.encode('utf-8')):
        print("        Reiter %d meldet nv=%d, '%s' hat %d Oktette"
              % (i, ist[i][1], w, len(w.encode('utf-8'))), file=sys.stderr)
        n += 1
print(n)
PY
)
num "Reiter, deren gemeldete Laenge nicht zu ihrem Namen passt" "${TABNV:-99}" eq 0
#
TABKURZ=$(python3 - "$SE" <<'PY'
import re, sys
ist = {}
txt = open(sys.argv[1], 'rb').read().decode('utf-8', 'replace')
for m in re.finditer(r'wlib: tab i=(\d+) .* nq=(\d+) nv=(\d+) t=', txt):
    ist[int(m.group(1))] = (int(m.group(2)), int(m.group(3)))
print(sum(1 for (nq, nv) in ist.values() if nq != nv))
PY
)
echo "        gekuerzt gemalte Reiterbeschriftungen: ${TABKURZ:-?} von $TABS"
num "und hoechstens zwei der elf Reiter muessen gekuerzt werden" \
    "${TABKURZ:-99}" le 2
TABZEIL=$(python3 - "$SE" <<'PYZ'
import re, sys
txt = open(sys.argv[1], 'rb').read().decode('utf-8', 'replace')
ist = {}
for m in re.finditer(r'wlib: tab i=(\d+) x=\d+ y=(\d+) ', txt):
    ist[int(m.group(1))] = int(m.group(2))
print(len(set(ist.values())))
PYZ
)
echo "        different rows of the tab bar: ${TABZEIL:-?}"
# two rows at the width of this window in English, three in German (the rows are
# filled by MEASURED width now): what is asserted is that the bar wrapped
num "und die Reiterleiste hat dafuer mehrere Zeilen (sie bricht um, sie schneidet nicht)" "${TABZEIL:-0}" ge 2
BARBAD=0
for p in $PRESETS; do
    f="$TMPD/s-$p/serial.txt"
    [ -s "$f" ] || { BARBAD=$((BARBAD+1)); continue; }
    want=$(grep -aE '^edge=' "$LOOK/$p" | cut -d= -f2)
    got=$(grep -a 'taskbar: conf ' "$f" | grep -aE 'ename=[a-z]+' | tail -1 | grep -oE 'ename=[a-z]+' | cut -d= -f2)
    [ "$want" = "$got" ] || { echo "        $p: Leiste $got statt $want"; BARBAD=$((BARBAD+1)); }
done
num "in jeder Aufnahme sitzt die Leiste an der Kante, die die Vorlage nennt" "$BARBAD" eq 0
SHBAD=0
for p in $PRESETS; do
    f="$TMPD/s-$p/serial.txt"
    want=$(grep -aE '^shape=' "$LOOK/$p" | cut -d= -f2)
    got=$(grep -a 'taskbar: shape file=' "$f" 2>/dev/null | tail -1 | grep -oE 'file=[a-z]+' | cut -d= -f2)
    [ -z "$got" ] && got=$(grep -a 'shape file=' "$f" 2>/dev/null | tail -1 | grep -oE 'file=[a-z]+' | cut -d= -f2)
    [ "$want" = "$got" ] || { echo "        $p: Form $got statt $want"; SHBAD=$((SHBAD+1)); }
done
num "und der Formsatz ist der, den die Vorlage nennt" "$SHBAD" eq 0
SHOTCHK=0
for p in $PRESETS; do
    o=$(python3 tools/themestore/shotcheck.py "$TMPD/s-$p/desktop.ppm" \
        "$TMPD/s-$p/serial.txt" 2>&1 | head -1)
    e=$(printf '%s' "$o" | grep -oE 'empty [0-9]+' | grep -oE '[0-9]+')
    c=$(printf '%s' "$o" | grep -oE 'cut [0-9]+' | grep -oE '[0-9]+')
    ov=$(printf '%s' "$o" | grep -oE 'overlapping [0-9]+' | grep -oE '[0-9]+')
    if [ "${e:-1}" != 0 ] || [ "${c:-1}" != 0 ] || [ "${ov:-1}" != 0 ]; then
        echo "        $p: $o"
        SHOTCHK=$((SHOTCHK+1))
    fi
done
num "und in keiner der zehn Aufnahmen eine leere, abgeschnittene oder ueberlappende Beschriftung" \
    "$SHOTCHK" eq 0

# ============================================== 11. RUNDE GLAS
echo
echo "== 11. window rounding (the glass level has its own gate: tools/glasslevel) =="

for r in 0 12 24; do
    bash tools/themestore/build.sh "$TMPD/rad$r" extra='einst' uitrace=yes \
        keep=yes radius="$r" > "$TMPD/rad$r.log" 2>&1
    f="$TMPD/rad$r/serial.txt"
    g=$(grep -a 'settings: glass level=[0-9]* radius=' "$f" | tail -1 \
        | grep -oE 'radius=[0-9]+' | cut -d= -f2)
    if [ -z "${g:-}" ]; then
        echo "        (Leitung verschraenkt, rad$r wird einmal wiederholt)"
        bash tools/themestore/build.sh "$TMPD/rad$r" extra='einst' \
            uitrace=yes keep=yes radius="$r" > "$TMPD/rad$r.log" 2>&1
        g=$(grep -a 'settings: glass level=[0-9]* radius=' "$f" | tail -1 \
            | grep -oE 'radius=[0-9]+' | cut -d= -f2)
    fi
    same "Radius $r kommt in der laufenden Darstellung an" "$r" "${g:-}"
    MAXR=$(grep -aoE 'wlib: radius role=[0-3] r=[0-9]+' "$f" \
        | grep -oE 'r=[0-9]+$' | cut -d= -f2 | sort -n | tail -1)
    TYPEN=$(grep -aoE 'wlib: radius .*typ=[a-z]+' "$f" \
        | grep -oE 'typ=[a-z]+' | sort -u | wc -l)
    num "und $TYPEN Widgetarten melden, mit welchem Radius sie gemalt haben" \
        "$TYPEN" ge 8
    #
    MINR=$(grep -aoE 'wlib: radius role=[0-3] r=[0-9]+' "$f" \
        | grep -oE 'r=[0-9]+$' | cut -d= -f2 | sort -n | head -1)
    ECKIG=$(grep -aoE 'wlib: radius role=[0-3] r=0 typ=[a-z]+' "$f" \
        | grep -oE 'typ=[a-z]+' | sort -u | wc -l)
    if [ "$r" = 0 ]; then
        num "bei Radius 0 malt KEIN Widget eine Rundung" "${MAXR:-99}" eq 0
        num "und auch das kleinste gemalte Mass ist 0" "${MINR:-99}" eq 0
        R0MAX=${MAXR:-0}
    else
        num "bei Radius $r ist der groesste gemalte Radius groesser als bei 0" \
            "${MAXR:-0}" gt "${R0MAX:-0}"
        num "und bei Radius $r rundet auch das KLEINSTE Widget (Rollen 0..3)" \
            "${MINR:-0}" gt 0
        num "und bei Radius $r ist kein gemeldeter Widgettyp eckig geblieben" \
            "${ECKIG:-99}" eq 0
    fi
    cp "$TMPD/rad$r/desktop.png" "$SHOTS/glas-radius-$r.png" 2>/dev/null
done
R12MAX=$(grep -aoE 'wlib: radius role=[0-3] r=[0-9]+' "$TMPD/rad12/serial.txt" \
    | grep -oE 'r=[0-9]+$' | cut -d= -f2 | sort -n | tail -1)
R24MAX=$(grep -aoE 'wlib: radius role=[0-3] r=[0-9]+' "$TMPD/rad24/serial.txt" \
    | grep -oE 'r=[0-9]+$' | cut -d= -f2 | sort -n | tail -1)
GRIFF=$(grep -aoE 'wlib: radius role=4 r=[0-9]+' "$TMPD/rad0/serial.txt" \
    | grep -oE 'r=[0-9]+$' | cut -d= -f2 | sort -n | tail -1)
num "der Griff des Reglers bleibt auch bei Radius 0 ein Kreis" "${GRIFF:-0}" gt 0
num "und 24 rundet staerker als 12 (Bildpunkte)" "${R24MAX:-0}" gt "${R12MAX:-0}"
lastbatch() { python3 - "$1" <<'PYL'
import re, sys
t = open(sys.argv[1], 'rb').read().decode('latin1')
i = t.rfind('settings: rect name=waa ')
for m in re.finditer(r'settings: rect name=[a-z]* x=\d+ y=\d+ w=\d+ h=\d+', t[i if i >= 0 else 0:]):
    print(m.group(0))
PYL
}
lastbatch "$TMPD/rad0/serial.txt" | sort -u > "$TMPD/rect0.txt"
lastbatch "$TMPD/rad24/serial.txt" | sort -u > "$TMPD/rect24.txt"
RDIFF=$(diff "$TMPD/rect0.txt" "$TMPD/rect24.txt" | grep -c '^[<>]' || true)
if [ "${RDIFF:-0}" != 0 ]; then diff "$TMPD/rect0.txt" "$TMPD/rect24.txt" | head -12 | sed 's/^/        /'; fi
num "und kein einziges Rechteck der Seite wandert zwischen Radius 0 und 24" \
    "$RDIFF" eq 0
num "und es sind ueberhaupt Rechtecke gemessen worden" \
    "$(grep -c . "$TMPD/rect0.txt")" ge 20
WX0=$(grep -ao 'name=win x=[0-9]*' "$TMPD/rad24/serial.txt" | tail -1 | cut -d= -f3)
WY0=$(grep -ao 'name=win x=[0-9]* y=[0-9]*' "$TMPD/rad24/serial.txt" | tail -1 \
      | grep -oE 'y=[0-9]+' | cut -d= -f2)
for r in 0 12 24; do
    E=$(python3 tools/themestore/glascheck.py ecke "$SHOTS/glas-radius-$r.png" \
        "${WX0:-20}" "${WY0:-3}" 24)
    eval "T$r=$(printf '%s' "$E" | grep -oE 'tiefe=[0-9]+' | cut -d= -f2)"
    eval "W$r=$(printf '%s' "$E" | grep -oE 'weich=[0-9]+' | cut -d= -f2)"
    echo "        Radius $r: $E"
done
num "bei Radius 12 ist die Ecke wirklich abgeschnitten (Bildpunkte)" "${T12:-0}" ge 8
num "und bei 24 tiefer als bei 12" "${T24:-0}" gt "${T12:-0}"
# 12 -> 8 (03.10.2026, r120): `surface-sunken` -- the top of the desktop
# gradient behind the window -- moved one ramp step (it was the fill of the
# fields), the ground behind the corner has another tint and the tool counts
# 11 rows with a blend tone instead of 14. A staircase still measures 0
# (the counter-check above at radius 0), so 8 still separates smoothing
# from none.
num "die Rundung bei 24 ist kantengeglaettet (Zeilen mit Mischton)" "${W24:-0}" ge 8
num "und die bei 12 auch" "${W12:-0}" ge 3
num "GEGENPROBE: bei Radius 0 ist die Ecke ein rechter Winkel" "${T0:-99}" eq 0
num "und hat keinen einzigen Mischton -- da ist nichts zu glaetten" "${W0:-99}" eq 0

RH=$(grep -ao 'wm: border x=[0-9]* y=[0-9]* w=[0-9]* h=[0-9]* r=[0-9]*' \
     "$TMPD/rad24/serial.txt" | awk -F'[= ]' '$8 >= 400' | tail -1)
if [ -z "${RH:-}" ]; then
    echo "        (no frame row, rad24 is repeated once)"
    bash tools/themestore/build.sh "$TMPD/rad24" extra='einst' uitrace=yes \
        keep=yes radius=24 > "$TMPD/rad24.log" 2>&1
    RH=$(grep -ao 'wm: border x=[0-9]* y=[0-9]* w=[0-9]* h=[0-9]* r=[0-9]*' \
         "$TMPD/rad24/serial.txt" | awk -F'[= ]' '$8 >= 400' | tail -1)
fi
echo "        ${RH:-NO frame line}"
RHX=$(printf '%s' "$RH" | grep -oE ' x=[0-9]+' | cut -d= -f2)
RHY=$(printf '%s' "$RH" | grep -oE ' y=[0-9]+' | cut -d= -f2)
RHW=$(printf '%s' "$RH" | grep -oE ' w=[0-9]+' | cut -d= -f2)
RHH=$(printf '%s' "$RH" | grep -oE ' h=[0-9]+' | cut -d= -f2)
RHR=$(printf '%s' "$RH" | grep -oE ' r=[0-9]+' | cut -d= -f2)
same "der Server meldet das Rechteck, das er mit Radius 24 gemalt hat" \
    "24" "${RHR:-}"
ECKBAD=0; ECKWEICH=99; ECKTIEF=99
for wo in ol or ul ur; do
    ex=${RHX:-20}; ey=${RHY:-3}
    [ "$wo" = or ] || [ "$wo" = ur ] && ex=$(( ${RHX:-20} + ${RHW:-760} - 24 ))
    [ "$wo" = ul ] || [ "$wo" = ur ] && ey=$(( ${RHY:-3} + ${RHH:-566} - 24 ))
    E=$(python3 tools/themestore/glascheck.py ecke \
        "$SHOTS/glas-radius-24.png" "$ex" "$ey" 24 "$wo" 2>&1)
    echo "        $E"
    t=$(printf '%s' "$E" | grep -oE 'tiefe=[0-9]+' | cut -d= -f2)
    wq=$(printf '%s' "$E" | grep -oE 'weich=[0-9]+' | cut -d= -f2)
    [ -n "${t:-}" ] && [ -n "${wq:-}" ] || { ECKBAD=$((ECKBAD+1)); continue; }
    [ "$t" -lt "$ECKTIEF" ] && ECKTIEF=$t
    [ "$wq" -lt "$ECKWEICH" ] && ECKWEICH=$wq
done
num "alle vier Fensterecken sind gemessen worden" "$ECKBAD" eq 0
num "und die FLACHSTE der vier ist bei Radius 24 immer noch rund (tiefe)" \
    "$ECKTIEF" gt 0
num "und die HAERTESTE der vier ist kantengeglaettet (Zeilen mit Mischton)" \
    "$ECKWEICH" ge 6
ECK0=0
for wo in ol or ul ur; do
    ex=${RHX:-20}; ey=${RHY:-3}
    [ "$wo" = or ] || [ "$wo" = ur ] && ex=$(( ${RHX:-20} + ${RHW:-760} - 24 ))
    [ "$wo" = ul ] || [ "$wo" = ur ] && ey=$(( ${RHY:-3} + ${RHH:-566} - 24 ))
    t=$(python3 tools/themestore/glascheck.py ecke \
        "$SHOTS/glas-radius-0.png" "$ex" "$ey" 24 "$wo" 2>&1 \
        | grep -oE 'tiefe=[0-9]+' | cut -d= -f2)
    [ "${t:-99}" = 0 ] || ECK0=$((ECK0+1))
done
num "GEGENPROBE: bei Radius 0 ist keine der vier Ecken rund" "$ECK0" eq 0

KART=$(python3 - "$TMPD/rad0/serial.txt" <<'PYK2'
import re, sys
roh = open(sys.argv[1], 'rb').read().decode('latin1')
w = re.findall(r'settings: rect name=win x=\d+ y=\d+ w=\d+ h=\d+ ax=(\d+) ay=(\d+)', roh)
rects = re.findall(r'settings: rect name=(kart[a-z]*) x=(\d+) y=(\d+)'
                   r' w=(\d+) h=(\d+)', roh)
gesehen = {}
for nm, x, y, bw, bh in rects:
    gesehen[nm] = (int(x), int(y), int(bw), int(bh))
for nm in sorted(gesehen):
    x, y, bw, bh = gesehen[nm]
    if not w:
        break
    print(nm, int(w[-1][0]) + x, int(w[-1][1]) + y, bw, bh)
PYK2
)
KARTN=0
while read -r nm kx ky kw kh; do
    [ -n "${nm:-}" ] || continue
    KARTN=$((KARTN+1))
    L0=$(python3 tools/themestore/glascheck.py linien \
         "$SHOTS/glas-radius-0.png" "$kx" "$((ky-4))" "$kw" "$((kh+8))" 2>&1 | tail -1)
    L24=$(python3 tools/themestore/glascheck.py linien \
          "$SHOTS/glas-radius-24.png" "$kx" "$((ky-4))" "$kw" "$((kh+8))" 2>&1 | tail -1)
    echo "        $nm  Radius 0: $L0   Radius 24: $L24"
    N0=$(printf '%s' "$L0" | grep -oE 'linien=[0-9]+' | cut -d= -f2)
    N24=$(printf '%s' "$L24" | grep -oE 'linien=[0-9]+' | cut -d= -f2)
    num "in der Karte $nm stehen waagerechte Linien" "${N0:-0}" ge 2
    same "und bei Radius 24 sind es in $nm genauso viele (keine doppelte Kante)" \
        "${N0:-x}" "${N24:-y}"
done <<EOF
$KART
EOF
num "und es sind ueberhaupt Karten gemessen worden" "$KARTN" ge 2


RR=$(grep -ac '^fn fill_round(' kernel/ui/wm/wmdraw.fi)
BL=$(grep -ac '^fn blend(' lib/fui/comp.fi)
BL2=$(grep -ac '^fn blend(' kernel/ui/wm/wmdraw.fi)
num "genau eine Stelle im Fensterserver malt ein rundes Rechteck" "$RR" eq 1
num "und genau eine mischt (lib/fui/comp.fi, vom Fensterserver und von wmd geteilt)" "$BL" eq 1
num "und der Fensterserver hat keinen eigenen Mischer daneben" "$BL2" eq 0
GM=$(grep -ac '^fn glass_mix(' kernel/ui/wm/wmglass.fi)
num "und genau eine entscheidet, wie deckend ein Punkt ist" "$GM" eq 1
#
CC=$(grep -rac '^fn corner_cov(' --include=*.fi kernel/ lib/ module/ pkg/ \
     2>/dev/null | awk -F: '{ n += $2 } END { print n+0 }')
num "der Eckenabtaster steht GENAU EINMAL im Baum (ausser vendor/)" "$CC" eq 1
same "und zwar in lib/corner.fi, wo beide Ringe ihn uebersetzen" "lib/corner.fi" \
    "$(grep -rla '^fn corner_cov(' --include=*.fi kernel/ lib/ module/ pkg/ \
       2>/dev/null | head -1)"
#
mkdir -p "$TMPD/gegen/lib"
printf 'fn corner_cov(dx: u64) -> u64 {\n    return 0\n}\n' \
    > "$TMPD/gegen/lib/.zweiter-abtaster-probe.fi"
CC2=$(grep -rac '^fn corner_cov(' --include=*.fi kernel/ lib/ module/ pkg/ \
      "$TMPD/gegen/lib/" \
      2>/dev/null | awk -F: '{ n += $2 } END { print n+0 }')
num "GEGENPROBE: ein zweiter Abtaster im Baum wird gefunden" "$CC2" eq 2
#
LISTE=tools/themestore/raster.liste
#
RASTERPAT='^fn [a-z_0-9]*(round|blend|mix8|rrect|rund|ecke|deckung|misch'
RASTERPAT="$RASTERPAT|mix|fill_a|fill_clip|fill_round|ring_round)[a-z_0-9]*\\("
grep -rEona "$RASTERPAT" kernel/ \
    --include=*.fi | sed 's/:[0-9]*:fn / /' | sed 's/($//' | sort -u \
    > "$TMPD/raster.gefunden"
grep -avE '^\s*(#|$)' "$LISTE" | awk '{ print $1, $2 }' | sort -u \
    > "$TMPD/raster.erlaubt"
RFEHLT=$(comm -23 "$TMPD/raster.gefunden" "$TMPD/raster.erlaubt" | wc -l)
RALT=$(comm -13 "$TMPD/raster.gefunden" "$TMPD/raster.erlaubt" | wc -l)
comm -3 "$TMPD/raster.gefunden" "$TMPD/raster.erlaubt" | sed 's/^/        /'
num "jeder Rasterer und Mischer im BAUM steht in $LISTE mit Begruendung" \
    "$RFEHLT" eq 0
num "und kein Eintrag der Liste ist verwaist" "$RALT" eq 0
num "es sind wirklich Funde gemessen worden" \
    "$(grep -c . "$TMPD/raster.gefunden")" ge 60
#
mkdir -p "$TMPD/gegen"
printf 'fn zweimischer(a: u64, b: u64) -> u64 {\n    return (a + b) / 2\n}\n' \
    > "$TMPD/gegen/zweimischer-probe.fi"
{ grep -rEona "$RASTERPAT" kernel/ --include=*.fi
  grep -Eona "$RASTERPAT" < "$TMPD/gegen/zweimischer-probe.fi" \
      | sed 's|^|kernel/user/.zweimischer-probe.fi:|'
} | sed 's/:[0-9]*:fn / /' | sed 's/($//' | sort -u \
    > "$TMPD/raster.gegenprobe"
RGEG=$(comm -23 "$TMPD/raster.gegenprobe" "$TMPD/raster.erlaubt" | wc -l)
num "GEGENPROBE: eine untergeschobene 'fn zweimischer(' faellt auf" \
    "$RGEG" eq 1
RKURZ=$(grep -avE '^\s*(#|$)' "$LISTE" | awk 'NF < 8 { n++ } END { print n+0 }')
num "und jeder Eintrag begruendet sich in einem ganzen Satz" "$RKURZ" eq 0
bash tools/themestore/build.sh "$TMPD/ruhe" extra='einst' \
    wallpaper=hell uitrace=yes keep=yes > "$TMPD/ruhe.log" 2>&1
bash tools/themestore/build.sh "$TMPD/zug" extra='einst wighalt=60' \
    wallpaper=hell uitrace=yes keep=yes click="400,10>400,600>400,10" \
    > "$TMPD/zug.log" 2>&1
SELF=$(grep -a 'wm: glastest ' "$TMPD/ruhe/serial.txt" | tail -1)
SN=$(printf '%s' "$SELF" | grep -oE 'glastest [0-9]+' | grep -oE '[0-9]+')
SM=$(printf '%s' "$SELF" | grep -oE '/ [0-9]+' | grep -oE '[0-9]+')
same "der Selbsttest der Mischung und des Weichzeichners laeuft durch" \
    "${SM:-7}" "${SN:-0}"
ZD=$(python3 tools/themestore/glascheck.py diff "$TMPD/zug/desktop.png" \
     "$TMPD/ruhe/desktop.png" | grep -oE 'diff [0-9]+' | cut -d' ' -f2)
num "nach dem Zug unter der Leiste bleibt kein Bildpunkt stehen" "${ZD:-9999}" eq 0
ZG=$(grep -a 'wm: schlieren ' "$TMPD/zug/serial.txt" | tail -1 \
     | grep -oE 'grow=[0-9]+' | cut -d= -f2)
num "und die Schlierenregel hat wirklich gegriffen" "${ZG:-0}" ge 1
bash tools/themestore/build.sh "$TMPD/nogrow" extra='einst noglasgrow' \
    wallpaper=hell uitrace=yes keep=yes \
    click="400,10>400,600>400,10" > "$TMPD/nogrow.log" 2>&1
NG=$(grep -a 'wm: schlieren ' "$TMPD/nogrow/serial.txt" | tail -1)
same "GEGENPROBE: mit noglasgrow steht die Regel still" "1" \
    "$(printf '%s' "$NG" | grep -oE 'aus=[0-9]+' | cut -d= -f2)"
same "und sie hat dort kein einziges Rechteck aufgezogen" "0" \
    "$(printf '%s' "$NG" | grep -oE 'grow=[0-9]+' | cut -d= -f2)"

bash tools/themestore/build.sh "$TMPD/zug1" extra='einst wighalt=60' \
    wallpaper=hell uitrace=yes keep=yes click="400,10>400,210" \
    > "$TMPD/zug1.log" 2>&1
num "ein Griff in die Titelleiste ZIEHT das Fenster (Zahl der Groessenaenderungen)" \
    "$({ grep -ac 'wm: zieh ' "$TMPD/zug1/serial.txt" || true; })" eq 0
ZW=$(grep -ao 'wlib: win id=[0-9]* x=[0-9]* y=[0-9]* w=[0-9]* h=[0-9]*' \
     "$TMPD/zug1/serial.txt" \
     | awk '{ w=$0; sub(/.* w=/, "", w); sub(/ .*/, "", w)
              if (w+0 < 1200 && w+0 >= best+0) { best=w; line=$0 } } END { print line }')
# r381: the task bar is a `wlib` window now (scene window 0) and reports itself, 1280 wide:
# the widest window is the bar. Windows as wide as the screen are not the one that is dragged.
ZWY=$(printf '%s' "$ZW" | grep -oE ' y=[0-9]+' | grep -oE '[0-9]+')
ZWH=$(printf '%s' "$ZW" | grep -oE ' h=[0-9]+' | grep -oE '[0-9]+')
ZWW=$(printf '%s' "$ZW" | grep -oE ' w=[0-9]+' | grep -oE '[0-9]+')
num "und es steht danach woanders als vorher (y)" "${ZWY:-3}" gt 100
LEIY=$(grep -a 'taskbar: STEHT ' "$TMPD/zug1/serial.txt" | tail -1 \
       | grep -oE 'y=[0-9]+' | cut -d= -f2)
#
VORY=$(grep -a 'wm: geklemmt ' "$TMPD/zug1/serial.txt" | tail -1 \
       | grep -oE 'vory=[0-9]+' | cut -d= -f2)
LEIH=$(grep -a 'taskbar: geom ' "$TMPD/zug1/serial.txt" | tail -1 \
       | grep -oE ' h=[0-9]+' | grep -oE '[0-9]+')
OVH=$(( ${VORY:-${ZWY:-3}} + ${ZWH:-0} + 24 - ${LEIY:-772} ))
[ "$OVH" -gt "${LEIH:-28}" ] && OVH=${LEIH:-28}
UEB=$(( OVH * ${ZWW:-0} ))
[ "$UEB" -lt 0 ] && UEB=0
echo "        window ${ZWW:-?}x${ZWH:-?} at y=${ZWY:-?} (before clamping y=${VORY:-${ZWY:-?}}), bar from y=${LEIY:-?}"
num "das Fenster reicht wirklich unter die Leiste (Bildpunkte Ueberlappung)" \
    "$UEB" ge 1000
#
UPX=$(grep -a 'wm: schlieren ' "$TMPD/zug1/serial.txt" | tail -1 \
      | grep -oE 'unterpx=[0-9]+' | cut -d= -f2)
echo "        Wirt: $UEB Bildpunkte, Server: ${UPX:-0}"
num "der Server hat dieselbe Schnittflaeche gesehen" "${UPX:-0}" ge 1000
ABW=$(( ${UPX:-0} - UEB ))
[ "$ABW" -lt 0 ] && ABW=$(( -ABW ))
num "und beide Rechnungen weichen um weniger als ein Zehntel ab" \
    "$(( ABW * 10 ))" lt "$UEB"
num "GEGENPROBE: ohne Zug steht kein Fenster unter der Leiste" \
    "$(grep -a 'wm: schlieren ' "$TMPD/ruhe/serial.txt" | tail -1 \
       | grep -oE 'unterpx=[0-9]+' | cut -d= -f2)" eq 0
ZOUT=$(python3 tools/themestore/shotcheck.py "$TMPD/zug1/desktop.ppm" \
       "$TMPD/zug1/serial.txt" 2>&1 | head -1)
echo "        $ZOUT"
num "nach dem Zug OHNE Rueckweg: leere Beschriftungen" \
    "$(printf '%s' "$ZOUT" | grep -oE 'empty [0-9]+' | grep -oE '[0-9]+')" eq 0
num "und abgeschnittene" \
    "$(printf '%s' "$ZOUT" | grep -oE ' cut [0-9]+' | grep -oE '[0-9]+')" eq 0
cp "$TMPD/zug1/desktop.png" "$SHOTS/glas-zug-unter-die-leiste.png" 2>/dev/null
[ -s "$SHOTS/glas-zug-unter-die-leiste.png" ] \
    && ok "and the capture for it is in $SHOTS" \
    || bad "the capture of the move is missing"
#
mkdir -p "$GSHOTS"
cp "$TMPD/zug/desktop.png" \
   "$GSHOTS/10-zug-hin-und-zurueck-keine-schlieren.png" 2>/dev/null
cp "$TMPD/zug1/desktop.png" \
   "$GSHOTS/19-zug-unter-die-leiste-neu.png" 2>/dev/null
[ -s "$GSHOTS/19-zug-unter-die-leiste-neu.png" ] \
    && ok "and the move without a way back as its own capture (19)" \
    || bad "the capture of the move without a way back is missing"

# ---- 11f3. (fix-r4-2, CHANGED 04.10.2026 for the Dell) THE END POSITION
#            KEEPS A HANDLE -- THE WINDOW MAY STICK OUT.
#
# Until 04.10.2026 `wm.drag_klemmen` put the WHOLE window back on the work
# area when the button went up (fix-r4-2: picture 15 showed a window whose
# body hung below the screen). the Boss, Dell: "a window pushed a little over
# the edge jumps back at once" -- he wants it the way Windows and Linux do
# it. Since then the window may stick out left, right and below; what is
# kept is a handle: the title bar stays on the work area (above the bar),
# and at least 96 px stay in sight sideways (tools/fourbugs/run.sh measures
# the rule itself, with a counter-proof). So what is asked here changed with
# it: the title bar of the end position lies above the bar, the server says
# where the window ended (`wm: abgelegt`), and the labels that ARE on the
# screen are neither empty nor overlapping. "The slider block is fully
# visible" is no longer a promise of the window server.
#
echo
echo "== 11f3. the end position keeps a handle (the window may overhang) =="
bash tools/themestore/build.sh "$TMPD/zug2" extra='einst wighalt=60' \
    wallpaper=hell uitrace=yes keep=yes click="400,10>600,600" \
    > "$TMPD/zug2.log" 2>&1
cp "$TMPD/zug2/desktop.png" \
   "$GSHOTS/22-zug-endlage-unter-der-leiste.png" 2>/dev/null
[ -s "$GSHOTS/22-zug-endlage-unter-der-leiste.png" ] \
    && ok "and the end position of the wide move as its own capture (22)" \
    || bad "the capture of the end position under the bar is missing"
for z in zug1 zug2; do
    GA=$(grep -a 'wm: abgelegt ' "$TMPD/$z/serial.txt" | tail -1)
    echo "        $z: ${GA:-NO end position reported}"
    KY=$(printf '%s' "$GA" | grep -oE ' y=[0-9]+' | grep -oE '[0-9]+')
    LY=$(grep -a 'taskbar: STEHT ' "$TMPD/$z/serial.txt" | tail -1 \
         | grep -oE 'y=[0-9]+' | cut -d= -f2)
    num "$z: der Server hat die Endlage gemeldet" "$(printf '%s' "$GA" | grep -c abgelegt)" eq 1
    num "$z: die Titelleiste liegt ueber der Leiste (Griff bleibt)" \
        "$(( ${KY:-9999} + 24 ))" le "${LY:-772}"
    SOUT=$(python3 tools/themestore/shotcheck.py "$TMPD/$z/desktop.ppm" \
           "$TMPD/$z/serial.txt" 2>&1 | head -1)
    echo "        $SOUT"
    for f in empty overlapping; do
        num "$z: $f" \
            "$(printf '%s' "$SOUT" | grep -oE "$f [0-9]+" | head -1 \
               | cut -d' ' -f2)" eq 0
    done
done

num "Schmuck-Widgets sind von der Trefferpruefung ausgenommen" \
    "$(grep -ac 'fn only_decoration(' kernel/user/fuiapp/host/layout/hlcard.fi)" eq 1

GSHOT=0
for s in glas-radius-0 glas-radius-12 glas-radius-24; do
    [ -s "$SHOTS/$s.png" ] && GSHOT=$((GSHOT+1)) || echo "        $s: no image"
done
num "die drei Aufnahmen der Rundung" "$GSHOT" eq 3
GBAD=0
for pair in "rad0:glas-radius-0" "rad12:glas-radius-12" "rad24:glas-radius-24"; do
    d=${pair%%:*}
    o=$(python3 tools/themestore/shotcheck.py "$TMPD/$d/desktop.ppm" \
        "$TMPD/$d/serial.txt" 2>&1 | head -1)
    e=$(printf '%s' "$o" | grep -oE 'empty [0-9]+' | grep -oE '[0-9]+')
    c=$(printf '%s' "$o" | grep -oE 'cut [0-9]+' | grep -oE '[0-9]+')
    ov=$(printf '%s' "$o" | grep -oE 'overlapping [0-9]+' | grep -oE '[0-9]+')
    if [ "${e:-1}" != 0 ] || [ "${c:-1}" != 0 ] || [ "${ov:-1}" != 0 ]; then
        echo "        $d: $o"; GBAD=$((GBAD+1))
    fi
done
num "und in keiner von ihnen eine leere, abgeschnittene oder ueberlappende Beschriftung" \
    "$GBAD" eq 0

echo "== 12. addendum: the measured bar =="
#
BL=$(python3 tools/themestore/shotcheck.py "$TMPD/ruhe/desktop.ppm" "$TMPD/ruhe/serial.txt" --taskbar 2>&1 \
     | grep -a 'shotcheck: leiste')
echo "        $BL"
BN=$(printf '%s' "$BL" | grep -oE 'texts [0-9]+' | grep -oE '[0-9]+')
BE=$(printf '%s' "$BL" | grep -oE 'empty [0-9]+' | grep -oE '[0-9]+')
BC=$(printf '%s' "$BL" | grep -oE 'cut [0-9]+' | grep -oE '[0-9]+')
BO=$(printf '%s' "$BL" | grep -oE 'overlapping [0-9]+' | grep -oE '[0-9]+')
num "die Leiste meldet ihre Beschriftungen mit gemessener Breite" \
    "${BN:-0}" ge 3
num "und keine davon ist leer" "${BE:-9}" eq 0
num "und keine ragt aus ihrem Bedienelement heraus" "${BC:-9}" eq 0
num "und keine ueberlappt eine andere" "${BO:-9}" eq 0
BT=$(grep -aE '^taskbar: btn i=0 ' "$TMPD/ruhe/serial.txt" | tail -1 | sed -E 's/.* t=//')
if [ -n "$BT" ]; then
    ok "the window button of the bar carries the window title: $BT"
else
    bad "the window button of the bar has no title (symbol only)"
fi

echo
echo "== 11h. no label sits on a frame line =="
for pair in "set:Darstellung" "setv:Vorlagen"; do
    d=${pair%%:*}; nm=${pair##*:}
    LO=$(python3 tools/themestore/shotcheck.py "$TMPD/$d/desktop.ppm" \
         "$TMPD/$d/serial.txt" --linien 2>&1)
    LN=$(printf '%s' "$LO" | grep -oE 'linie [0-9]+' | grep -oE '[0-9]+')
    num "Seite $nm: Beschriftungen auf einer Rahmenlinie" "${LN:-99}" eq 0
    [ "${LN:-99}" = 0 ] || printf '%s\n' "$LO" | grep -a LINIE \
        | sed 's/^/        /'
done
python3 - "$TMPD/set/desktop.ppm" "$TMPD/set/serial.txt" \
         "$TMPD/linie.ppm" <<'PYL'
import sys
sys.path.insert(0, 'tools/themestore')
import shotcheck as S
w, h, d = S.read_ppm(sys.argv[1])
d = bytearray(d)
texts, wins, font = S.parse(sys.argv[2])
# r368: a label with room to its left (the probe wants ten pixels of line on each
# side; the status line "bereit" stands only 8 points from the window's edge)
st = [t for t in texts if t["t"].strip() and t["x"] >= 24][-1]
# r368: a scene window numbers its windows from 0 and the `wlib: win` lines
# carry the window HANDLE, so `wins[st["win"]]` finds nothing; the text itself
# says where its client area is (`ax=`/`ay=`), as `shotcheck.py` does.
if st["win"] in wins:
    win = dict(cx=wins[st["win"]]["cx"], cy=wins[st["win"]]["cy"],
               w=wins[st["win"]]["w"])
else:
    win = dict(cx=st.get("ax") or 0, cy=st.get("ay") or 0, w=w)
y = win["cy"] + st["base"] - 3
for x in range(win["cx"], min(win["cx"] + win["w"], w)):
    o = (y * w + x) * 3
    d[o], d[o + 1], d[o + 2] = 180, 180, 190
open(sys.argv[3], "wb").write(b"P6\n%d %d\n255\n" % (w, h) + bytes(d))
PYL
GL=$(python3 tools/themestore/shotcheck.py "$TMPD/linie.ppm" \
     "$TMPD/set/serial.txt" --linien 2>&1 \
     | grep -oE 'linie [0-9]+' | grep -oE '[0-9]+')
num "GEGENPROBE: eine gemalte Linie durch die Schrift wird gefunden" \
    "${GL:-0}" ge 1

echo
echo "== 11i. the line under the bar button follows the text =="
PI=$(python3 - "$TMPD/ruhe/serial.txt" <<'PYP'
import re
import sys
txt = open(sys.argv[1], 'rb').read().decode('latin1')
pil = {}
for m in re.finditer(r'taskbar: pill i=(\d+) x=(\d+) w=(\d+)'
                     r' tx=(\d+) tw=(\d+)', txt):
    if int(m.group(1)) < 100:
        pil[int(m.group(1))] = tuple(int(g) for g in m.groups()[1:])
txts = {}
for m in re.finditer(r'taskbar: text button x=(\d+) base=\d+ fg=\d+'
                     r' bg=\d+ tw=(\d+) t=', txt):
    txts[int(m.group(1))] = int(m.group(2))
breit = [(i, v) for i, v in pil.items() if v[1] != 6]
schlecht = []
for i, (px, pw, tx, tw) in breit:
    if (px, pw) != (tx, tw):
        schlecht.append('%d: Strich %d..%d, Wort %d..%d'
                        % (i, px, px + pw, tx, tx + tw))
    elif tx in txts and txts[tx] != tw:
        schlecht.append('%d: gemeldete Textbreite %d, Strich %d'
                        % (i, txts[tx], tw))
print(len(breit), len(schlecht), ';'.join(schlecht[:3]))
PYP
)
echo "        $PI"
num "Fensterknoepfe mit breitem Strich (der vordere)" \
    "$(printf '%s' "$PI" | cut -d' ' -f1)" ge 1
num "und Striche, die nicht auf der gemessenen Textbreite sitzen" \
    "$(printf '%s' "$PI" | cut -d' ' -f2)" eq 0

echo
echo "== 11j2. every reported button shows an outline =="
#
for pair in "set:Darstellung" "setv:Vorlagen"; do
    d=${pair%%:*}; nm=${pair##*:}
    KO=$(python3 tools/themestore/shotcheck.py "$TMPD/$d/desktop.ppm" \
         "$TMPD/$d/serial.txt" --knoepfe 2>&1)
    num "Seite $nm: gemessene Knoepfe" \
        "$(printf '%s' "$KO" | grep -oE 'knopf [0-9]+' | cut -d' ' -f2)" ge 1
    num "Seite $nm: Knoepfe ohne jede Umrisskante" \
        "$(printf '%s' "$KO" | grep -oE 'ohnekante [0-9]+' | cut -d' ' -f2)" \
        eq 0
    num "Seite $nm: Beschriftungen, die ueber ihren Knopf hinausragen" \
        "$(printf '%s' "$KO" | grep -oE 'ueberstand [0-9]+' | cut -d' ' -f2)" \
        eq 0
    printf '%s\n' "$KO" | grep -a BUTTON | sed 's/^/        /' || true
done
UEB=$(python3 - "$TMPD/setv/desktop.ppm" "$TMPD/setv/serial.txt" <<'PYU'
import re
import sys
sys.path.insert(0, 'tools/themestore')
import shotcheck as S
pic = S.Pic(sys.argv[1])
texts, wins, font = S.parse(sys.argv[2])
zaehl = {}
for t in texts:
    zaehl[t["win"]] = zaehl.get(t["win"], 0) + 1
win = max(zaehl, key=lambda k: zaehl[k])
texts = [t for t in texts if t["win"] == win and t["t"].strip()]
# r368: origin as in `shotcheck.py main` -- see the line counter-proof above
if win in wins:
    ox, oy = wins[win]["cx"], wins[win]["cy"]
else:
    ox, oy = texts[0].get("ax") or 0, texts[0].get("ay") or 0
roh = open(sys.argv[2], "rb").read().decode("latin1")
schnitt = roh.rfind("settings: rect name=waa ")
tail = roh[schnitt:] if schnitt >= 0 else roh
def enger(m):
    x, y, w, h, r, ax, ay = (int(g) for g in m.groups())
    for t in texts:
        tb = oy + t["base"]
        tx = ox + t["x"]
        if t["tw"] > 24 and ay <= tb <= ay + h and ax <= tx < ax + w:
            return ("wlib: button x=%d y=%d w=%d h=%d r=%d ax=%d ay=%d"
                    % (x, y, t["tw"] - 10, h, r, tx, ay))
    return m.group(0)
eng = re.sub(r"wlib: (?:knopf|button) x=(\d+) y=(\d+) w=(\d+) h=(\d+) r=(\d+)"
             r" ax=(-?\d+) ay=(-?\d+)", enger, tail)
gem, ohne, ueber, bad = S.knoepfe_messen(
    pic, eng, ox, oy, pic.w, pic.h, None, texts)
print(ueber)
PYU
)
num "GEGENPROBE: schmaler gerechnete Knoepfe lassen ihre Beschriftung ueberstehen" \
    "${UEB:-0}" ge 1
python3 - "$TMPD/set/desktop.ppm" "$TMPD/set/serial.txt" \
         "$TMPD/flach.ppm" <<'PYK'
import sys
sys.path.insert(0, 'tools/themestore')
import shotcheck as S
w, h, d = S.read_ppm(sys.argv[1])
d = bytearray(d)
roh = open(sys.argv[2], "rb").read().decode("latin1")
schnitt = roh.rfind("settings: rect name=waa ")
tail = roh[schnitt:] if schnitt >= 0 else roh
pic = S.Pic(sys.argv[1])
for m in S.BUTTON.finditer(tail):
    x, y, bw, bh, r, ax, ay = (int(g) for g in m.groups())
    grund = pic.at(ax - 8, ay + bh // 2)
    if grund is None:
        continue
    from collections import Counter
    cnt = Counter()
    for j in range(0, bh):
        for i in range(0, bw):
            if 0 <= ax + i < w and 0 <= ay + j < h:
                cnt[pic.at(ax + i, ay + j)] += 1
    flaeche = cnt.most_common(1)[0][0] if cnt else grund
    for j in range(-2, bh + 2):
        for i in range(-2, bw + 2):
            X, Y = ax + i, ay + j
            if not (0 <= X < w and 0 <= Y < h):
                continue
            p = pic.at(X, Y)
            if max(abs(p[k] - grund[k]) for k in range(3)) > 90 \
                    and max(abs(p[k] - flaeche[k]) for k in range(3)) > 40:
                continue          # das ist die Schrift, die bleibt
            o = (Y * w + X) * 3
            d[o], d[o + 1], d[o + 2] = grund
open(sys.argv[3], "wb").write(b"P6\n%d %d\n255\n" % (w, h) + bytes(d))
PYK
KG=$(python3 tools/themestore/shotcheck.py "$TMPD/flach.ppm" \
     "$TMPD/set/serial.txt" --knoepfe 2>&1 \
     | grep -oE 'ohnekante [0-9]+' | cut -d' ' -f2)
num "GEGENPROBE: ein flach uebermalter Knopf wird gefunden" "${KG:-0}" ge 1

echo
echo "== 11k. the preview tile: one shape, and the name is fully there =="
KINNEN=0
KZAHL=0
while read -r kx ky kw kh; do
    [ -n "$kx" ] || continue
    [ -s "$TMPD/setv/desktop.png" ] || continue
    O=$(python3 tools/themestore/glascheck.py kachel \
        "$TMPD/setv/desktop.png" "$kx" "$ky" "$kw" "$kh" \
        "${KACHR:-12}" 2>&1 | tail -1)
    ki=$(printf '%s' "$O" | grep -oE 'innen=[0-9]+' | cut -d= -f2)
    KINNEN=$((KINNEN + ${ki:-99}))
    KZAHL=$((KZAHL + 1))
    [ "${ki:-9}" = 0 ] || echo "        $ky: $O"
done <<EOF
$KACHELN
EOF
num "gemessene Kacheln (eine Vorschaukachel seit der Seitenumstellung)" "$KZAHL" ge 1
num "Bildpunkte, die in der Flaeche einer Kachel fehlen (Loecher)" \
    "$KINNEN" eq 0
KL1=$(printf '%s\n' "$KACHELN" | head -1)
set -- $KL1
python3 - "$TMPD/setv/desktop.png" "$TMPD/kachelloch.png" "$1" "$2" <<'PYL'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
x, y = int(sys.argv[3]), int(sys.argv[4])
grund = im.getpixel((x - 6, y + 16))
for j in range(14, 19):
    for i in range(1, 9):
        im.putpixel((x + i, y + j), grund)
im.save(sys.argv[2])
PYL
KLO=$(python3 tools/themestore/glascheck.py kachel "$TMPD/kachelloch.png" \
      "$1" "$2" "$3" "$4" "${KACHR:-12}" 2>&1 | tail -1)
echo "        GEGENPROBE: $KLO"
num "GEGENPROBE: ein gestanztes Loch wird gefunden" \
    "$(printf '%s' "$KLO" | grep -oE 'innen=[0-9]+' | cut -d= -f2)" ge 1
NC=$(python3 tools/themestore/namecheck.py "$TMPD/setv/desktop.png" \
     "$TMPD/setv/serial.txt" assets/themes "$TMPD/namenloch.png" 2>&1)
printf '%s\n' "$NC" | sed 's/^/        /'
num "gemalte Kachelnamen (genau die gewaehlte Vorlage)" \
    "$(printf '%s' "$NC" | grep -oE 'painted=[0-9]+' | cut -d= -f2)" \
    eq 1
num "Kachelnamen, die fehlen (alle anderen Vorlagen stehen nur im Auswahlfeld)" \
    "$(printf '%s' "$NC" | grep -oE "missing=[0-9]+" | cut -d= -f2)" \
    eq "$((NPRESET - 1))"
for z in shortened noink; do
    num "Kachelnamen, die $z sind" \
        "$(printf '%s' "$NC" | grep -oE "$z=[0-9]+" | cut -d= -f2)" eq 0
done
NL=$(python3 tools/themestore/namecheck.py "$TMPD/namenloch.png" \
     "$TMPD/setv/serial.txt" assets/themes 2>&1)
echo "        GEGENPROBE: $(printf '%s' "$NL" | head -1)"
num "GEGENPROBE: ein uebermaltes 'r' wird gefunden" \
    "$(printf '%s' "$NL" | grep -oE 'noink=[0-9]+' | cut -d= -f2)" ge 1

echo
#
MINDEST=200
GESAMT=$((pass + fail))
echo "THEMESTORE: $pass passed, $fail failed ($GESAMT Zusagen geprueft," \
     "Mindestzahl $MINDEST)"
if [ "$GESAMT" -lt "$MINDEST" ]; then
    echo "THEMESTORE: ABORTED -- only $GESAMT promises checked," \
         "das ist kein gruener Lauf"
    exit 1
fi
[ "$fail" -eq 0 ] || exit 1
exit 0
