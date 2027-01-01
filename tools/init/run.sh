#!/usr/bin/env bash
#
# Usage:  bash tools/init/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/pidkill.sh

export FIRNLIB="$(pwd)/lib"
. tools/lib/firnenv.sh
firnenv_need_firnc1
FC1=$FIRNC1
ULD=kernel/user/user.ld
BLOCKS=8192

NEU="init svc shutdown reboot"
BASIS="sh ls cat echo sleep true false k13t id"

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
[ -n "${KEEP_TMPD:-}" ] && trap - EXIT && echo "TMPD=$TMPD"

pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
is()  { if [ "$2" = "$3" ]; then ok "$1: $2"; else bad "$1: '$2', erwartet '$3'"; fi; }
has() { grep -qaF "$2" "$1" && ok "$3" || bad "$3 -- '$2' fehlt"; }
hasnot() { grep -qaF "$2" "$1" && bad "$3 -- '$2' steht da und sollte nicht" || ok "$3"; }
val() { grep -aoE "$2" "$1" | tail -1 | grep -oE '\-?[0-9]+$'; }
sp() {
    local f=$1 name=$2 col=$3 which=${4:-tail}
    grep -aoE "^$name (running|stopped|done|waiting|failed) [0-9]+ [0-9]+ [0-9]+ [0-9]+ [a-z,]+" "$f" \
        | $which -1 | awk -v c="$col" '{print $c}'
}

spn() {
    local f=$1 name=$2 col=$3 n=$4
    grep -aoE "^$name (running|stopped|done|waiting|failed) [0-9]+ [0-9]+ [0-9]+ [0-9]+ [a-z,]+" "$f" \
        | sed -n "${n}p" | awk -v c="$col" '{print $c}'
}

spmax() {
    local f=$1 name=$2 col=$3
    grep -aoE "^$name (running|stopped|done|waiting|failed) [0-9]+ [0-9]+ [0-9]+ [0-9]+ [a-z,]+" "$f" \
        | awk -v c="$col" '{print $c}' | sort -n | tail -1
}

# An OTA never writes /etc/inittab: a service of the image must be a built-in of init too, or devices installed
# earlier never start it. Exempt: the console shell, hwinv (writes a one-off inventory) and fsgrow (image copies only).
image_services() {
    sed -n "/OUT\/inittab\" <<'EOFTAB'/,/^EOFTAB/p" tools/usbimg/build.sh | grep -E '^[a-z]+:' | grep -vE '^(sh|hwinv|fsgrow):'
}
n=0
while read -r line; do
    n=$((n+1))
    grep -qF "\"$line\\0\"" kernel/user/init.fi && ok "init starts '${line%%:*}' without an inittab line" \
        || bad "service '$line' is in the image inittab but not built into init: updated devices never get it"
done < <(image_services)
[ "$n" -ge 3 ] && ok "$n image services checked" || bad "the image inittab was not found in tools/usbimg/build.sh"

[ -x "$FIRNC" ] || { echo "firnc0 missing: $FIRNC"; exit 1; }
if ! command -v qemu-system-x86_64 >/dev/null 2>&1; then
    echo "INIT: skipped, qemu-system-x86_64 missing"
    exit 0
fi

# ------------------------------------------------------- die Maschine

ACC=tcg
if [ -c /dev/kvm ] && [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    if qemu-system-x86_64 -accel kvm -m 32 -display none -no-reboot \
            -kernel /bin/true 2>&1 | grep -qi 'kvm'; then ACC=tcg; else ACC=kvm; fi
fi
CPU=""
[ "$ACC" = kvm ] && CPU="-cpu host"
echo "== 0. die Maschine =="
if [ "$ACC" = kvm ]; then
    ok "Beschleunigung: kvm (/dev/kvm, die echte CPU)"
else
    ok "acceleration: tcg (no usable /dev/kvm)"
fi

# ------------------------------------------------------------- 1. bauen

echo "== 1. build: the kernel and $(echo $NEU $BASIS | wc -w) programs in ring 3 =="

bash tools/build-kernel.sh "$TMPD/k0.img" --stufe 0 > "$TMPD/b0.txt" 2>&1 \
    && ok "firnc0 builds the kernel with /bin/init and the real restart" \
    || { bad "firnc0 does not build the kernel"; sed 's/^/        /' "$TMPD/b0.txt" | head -8; }
[ -f "$TMPD/k0.img" ] || { echo "INIT: $pass passed, $((fail+1)) failed"; exit 1; }

as --64 -o "$TMPD/crt.o" kernel/user/crt.s 2>/dev/null || bad "crt.s does not compile"

build_progs() { # stufe
    local s=$1 cc p rc=0
    if [ "$s" = 0 ]; then cc="$FIRNC"; else cc="$FC1"; fi
    for p in $NEU $BASIS; do
        "$cc" "kernel/user/$p.fi" -o "$TMPD/$p$s.o" >"$TMPD/e$p$s" 2>&1 || {
            bad "firnc$s does not compile $p.fi"
            sed 's/^/        /' "$TMPD/e$p$s" | head -6; rc=1; continue; }
        ld -T "$ULD" --defsym=USER_ENTRY="_F$s.u_start" \
            -o "$TMPD/$p$s.elf" "$TMPD/crt.o" "$TMPD/$p$s.o" 2>/dev/null || {
            bad "firnc$s: ld scheitert an $p"; rc=1; continue; }
        strip --strip-all "$TMPD/$p$s.elf"
    done
    return $rc
}
build_progs 0 && ok "firnc0 builds all $(echo $NEU $BASIS | wc -w) programs" \
             || bad "firnc0 does not build all programs"

undef=""
for p in $NEU; do
    u=$(nm -u "$TMPD/${p}0.elf" 2>/dev/null | awk '{print $NF}' | sed '/^$/d')
    [ -n "$u" ] && undef="$undef $p:$u"
done
[ -z "$undef" ] && ok "no new program has an undefined symbol" \
               || bad "undefinierte Symbole:$undef"

if python3 tools/kernel/memmap.py kernel > "$TMPD/karte.txt" 2>&1; then
    ok "$(tail -1 "$TMPD/karte.txt")"
else
    bad "der Kartenpruefer schlaegt an"; sed 's/^/        /' "$TMPD/karte.txt" | head -8
fi

# ---------------------------------------------------------- 2. die Faelle

echo "== 2. the images: /etc/inittab, /etc/ziel, /var/log =="

cat > "$TMPD/inittab" <<'TAB'
# name:ziele:art:befehl:optionen
blink:*:respawn:/bin/sleep 1
kaputt:*:respawn:/bin/false
sauber:*:respawn:/bin/true
proto:*:once:/bin/echo protokoll-zeile:log=/var/log/proto.log
words:*:once:/bin/echo word-one word-two word-three word-four word-five word-six:log=/var/log/proto.log
fenster:grafik:respawn:/bin/sleep 60
kons:konsole:respawn:/bin/sleep 60
spaet:*:once:/bin/echo netz-ist-da:netz
alt:respawn:/bin/sleep 60
sh:*:ctrl:/bin/sh
TAB
cat > "$TMPD/inittab2" <<'TAB2'
sh:*:ctrl:/bin/sh
sauber:*:respawn:/bin/true
TAB2
printf 'konsole\n' > "$TMPD/ziel"
printf 'grafik\n'  > "$TMPD/ziel-g"

cat > "$TMPD/dienste.sh" <<'SCRIPT'
echo ==BEGIN==
svc status
echo --SPAETER--
sleep 5
svc status
echo --TAFEL--
svc list
echo --ZIEL--
svc ziel
echo --PROTOKOLL--
cat /var/log/proto.log
echo --STEUER--
svc stop blink
svc start kaputt
sleep 2
svc status
echo --WAISE--
k13t waise
sleep 1
echo --ALIAS--
/usr/bin/env
echo alias-rc=$?
echo ==END==
SCRIPT

cat > "$TMPD/kurz.sh" <<'SCRIPT'
echo ==BEGIN==
sleep 4
svc status
echo ==END==
SCRIPT

SPEC=""
for p in $NEU $BASIS; do SPEC="$SPEC /bin/$p=$TMPD/${p}0.elf@755:0:0"; done
DIRS="/bin/ /etc/ /run/ /var/ /var/log/@755:0:0 /t/"
# /bin/env stands in with `true`: the image has no /usr/bin, init has to create the second name.
DATA="/t/dienste.sh=$TMPD/dienste.sh@644:0:0 /t/kurz.sh=$TMPD/kurz.sh@644:0:0 /bin/env=$TMPD/true0.elf@755:0:0"

bau() { # abbild ziel-datei
    bash tools/mkfsfi/mkfs.sh build "$1" $BLOCKS $DIRS $SPEC $DATA \
        "/etc/inittab=$TMPD/inittab@644:0:0" \
        "/etc/ziel=$2@644:0:0" > "$TMPD/mkfs.txt" 2>&1
}

bau "$TMPD/d0.img" "$TMPD/ziel" \
    && ok "mkfs.py builds an image with /bin/init, /etc/inittab (9 services) and /etc/ziel" \
    || { bad "mkfs.py failed"; sed 's/^/        /' "$TMPD/mkfs.txt" | head -5; }
bau "$TMPD/dg.img" "$TMPD/ziel-g" \
    && ok "and a second one that differs ONLY in /etc/ziel (graphics)" \
    || bad "mkfs.py failed (graphics)"
bash tools/mkfsfi/mkfs.sh build "$TMPD/dn.img" $BLOCKS $DIRS $SPEC $DATA \
    >/dev/null 2>&1 \
    && ok "and a third one WITHOUT /etc/inittab" \
    || bad "mkfs.py failed (without inittab)"
bash tools/mkfsfi/mkfs.sh build "$TMPD/d2.img" $BLOCKS $DIRS $SPEC $DATA \
    "/etc/inittab=$TMPD/inittab2@644:0:0" "/etc/ziel=$TMPD/ziel@644:0:0" \
    >/dev/null 2>&1 \
    && ok "and a fourth with exactly TWO lines -- for the negative test of the kernel bug" \
    || bad "mkfs.py failed (two lines)"

m=$(bash tools/mkfsfi/mkfs.sh meta "$TMPD/d0.img" /bin/init)
is "die Rechte von /bin/init im Abbild" "$m" "/bin/init 755 0 0"
m=$(bash tools/mkfsfi/mkfs.sh meta "$TMPD/d0.img" /etc/inittab)
is "und die von /etc/inittab" "$m" "/etc/inittab 644 0 0"

# Programs merged into the viewer: pins, bundle and command name follow at boot (kernel/user/retired.fi).
cat > "$TMPD/retired.sh" <<'SCRIPT'
echo ==BEGIN==
sleep 2
echo --START--
cat /etc/startpins.conf
echo --BAR--
cat /etc/taskbar.conf
echo --APPS--
ls /apps
/bin/pdfview
echo old-pdf-rc=$?
/bin/vplay
echo old-vplay-rc=$?
echo ==END==
SCRIPT
printf 'pins=calc,pdfview,vplay\n' > "$TMPD/startpins"
printf 'pins=explorer,vplay,viewer\n' > "$TMPD/taskbar"
bash tools/mkfsfi/mkfs.sh build "$TMPD/d4.img" $BLOCKS $DIRS /apps/ /apps/pdfview.osp/ $SPEC $DATA \
    "/t/retired.sh=$TMPD/retired.sh@644:0:0" "/bin/viewer=$TMPD/true0.elf@755:0:0" \
    "/apps/pdfview.osp/INFO=$TMPD/startpins@644:0:0" "/etc/startpins.conf=$TMPD/startpins@644:0:0" \
    "/etc/taskbar.conf=$TMPD/taskbar@644:0:0" "/etc/inittab=$TMPD/inittab2@644:0:0" "/etc/ziel=$TMPD/ziel@644:0:0" \
    > "$TMPD/mkfs.txt" 2>&1 && ok "an image with pins and a bundle of the retired viewers" \
    || { bad "mkfs.py failed (retired)"; sed 's/^/        /' "$TMPD/mkfs.txt" | head -5; }

# ---------------------------------------------------------- 3. die Laeufe

run_case() { # name abbild anhang zeitlimit [weitere qemu-argumente]
    local name=$1 img=$2 app=$3 limit=$4
    shift 4
    cp "$img" "$TMPD/live-$name.img"
    timeout "$limit" qemu-system-x86_64 -accel "$ACC" $CPU -kernel "$TMPD/k0.img" \
        -m 256 -append "$app" -serial "file:$TMPD/$name.txt" -display none \
        -drive "file=$TMPD/live-$name.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 "$@" >/dev/null 2>&1
    echo $?
}

BASE="nokbd nosched noproc nofs noring3"

echo "== 3. the run: eight services, a crash, a target =="
rc=$(run_case dienste "$TMPD/d0.img" "osum $BASE script=sh /t/dienste.sh" 300 -no-reboot)
F="$TMPD/dienste.txt"
is "die Maschine faehrt ueber ACPI herunter (QEMU beendet sich mit 0)" "$rc" "0"
has "$F" "osum: pid1 init" "der Kern startet init und nicht die Shell"
is "und der Kern sagt es auch" "$(val "$F" 'init=[0-9]+')" "1"
has "$F" "init: root=1" "init hat die Wurzel nachgeprueft und sie steht"
has "$F" "init: target=konsole" "das Ziel kommt aus /etc/ziel"
has "$F" "init: dienste=10" "init liest /etc/inittab und findet zehn Dienste"
has "$F" "alias-rc=0" "init gives /bin/env its second name /usr/bin/env"
hasnot "$F" "init: I am not process 1" "init IST der Prozess 1"

echo "-- 3a. respawn: the service that comes back"
first=$(sp "$F" blink 4 head)
later=$(spmax "$F" blink 4)
if [ -n "${later:-}" ] && [ "$later" -gt "${first:-0}" ]; then
    ok "a service with respawn is restarted: $first -> $later starts"
else bad "the service was not restarted (${first:-?} -> ${later:-?})"; fi
is "und er hat dabei KEINEN Rueckfall (er endet mit 0)" "$(sp "$F" blink 5 head)" "0"

echo "-- 3b. the fallback counter: five times, then stop"
has "$F" "init: abgeschaltet kaputt after 5 failed starts, 5 Starts" \
    "init schaltet den abstuerzenden Dienst nach genau fuenf Versuchen ab"
is "sein Zustand ist danach 'failed' und nicht 'running'" \
   "$(spn "$F" kaputt 2 2)" "failed"
is "er wurde GENAU fuenfmal gestartet" "$(spn "$F" kaputt 4 2)" "5"
is "und fuenf Rueckfaelle gezaehlt" "$(spn "$F" kaputt 5 2)" "5"
has "$F" "kaputt failed 0 5 5 0" \
    "und die ganze Zeile steht so im Mitschnitt: failed, pid 0, 5 Starts, 5 Fehler"

echo "-- 3c. THE NEGATIVE TEST: whoever exits with 0 is NEVER shut off"
sauber_n=$(spmax "$F" sauber 4)
if [ -n "${sauber_n:-}" ] && [ "$sauber_n" -gt 5 ]; then
    ok "der Dienst 'sauber' (/bin/true) hat $sauber_n Starts -- mehr als die Grenze"
else bad "'sauber' hat nur ${sauber_n:-?} Starts, die Gegenprobe traegt nicht"; fi
is "und trotzdem null Rueckfaelle" "$(spmax "$F" sauber 5)" "0"
if grep -qa "^sauber failed" "$F"; then
    bad "'sauber' wurde abgeschaltet -- die Grenze trifft das Falsche"
else ok "'sauber' wurde NICHT abgeschaltet: $(spn "$F" sauber 2 2)"; fi

echo "-- 3d. the target: what does not belong does not run"
is "der grafische Dienst steht still" "$(sp "$F" fenster 2 tail)" "stopped"
is "und wurde NULL mal gestartet -- in KEINER Ausgabe" "$(spmax "$F" fenster 4)" "0"
is "sein Ziel steht in der Zeile" "$(sp "$F" fenster 7 head)" "grafik"
is "und der konsolen-eigene Dienst laeuft" "$(sp "$F" kons 2 tail)" "running"

echo "-- 3e. only after the network"
is "der Dienst mit 'netz' wartet, weil dieser Lauf keine Karte hat" \
   "$(sp "$F" spaet 2 tail)" "waiting"
is "und wurde NULL mal gestartet -- in KEINER Ausgabe" "$(spmax "$F" spaet 4)" "0"
hasnot "$F" "netz-ist-da" "seine Zeile steht folglich nirgends"

echo "-- 3f. the old format of K13"
is "eine Zeile 'name:art:befehl' laeuft weiter" "$(sp "$F" alt 2 tail)" "running"
is "und sie gilt fuer JEDES Ziel" "$(sp "$F" alt 7 head)" "konsole,grafik"

echo "-- 3g. die Protokolldatei"
has "$F" "protokoll-zeile" "die Zeile des Dienstes 'proto' steht in /var/log/proto.log"
n=$(grep -ac 'protokoll-zeile' "$F")
is "und zwar GENAU EINMAL -- sie ging nicht auch auf die Konsole" "$n" "1"
has "$F" "word-one word-two word-three word-four word-five word-six" "a command with 7 words reaches the program complete (limit was 4)"

echo "-- 3h. svc: the table and the manual action"
has "$F" "SERVICE          STATE     PID  STARTS  ERRORS  UPTIME    TARGET" \
    "svc list zeigt eine Tafel mit Laufzeit und Neustarts"
has "$F" "services running" "und darunter, wieviele von wievielen laufen"
is "svc stop haelt einen Dienst an" "$(sp "$F" blink 2 tail)" "done"
kn=$(sp "$F" kaputt 4 tail)
if [ -n "${kn:-}" ] && [ "$kn" -gt 5 ]; then
    ok "svc start lifts the shutdown: $kn starts instead of the five at which it stood"
else bad "svc start did not touch the shut-off service again (${kn:-?})"; fi
if grep -qa "init: abgeschaltet kaputt after 5 failed starts, 10 Starts" "$F"; then
    ok "and the limit applies a SECOND time afterwards -- five new attempts, then off again"
else
    bad "after the manual action the limit does not apply once more"
fi

echo "-- 3i. Waisen und Leichen"
is "DIE WAISE FAELLT AN DEN PROZESS 1 und wird eingesammelt" \
   "$(val "$F" 'init: orphans=[0-9]+')" "1"
is "und am Ende steht keine Leiche mehr" "$(val "$F" 'zombies=[0-9]+')" "0"
has "$F" "power: acpi pm1a=" "die Abschaltung liest FADT und _S5_ aus der ACPI-Tafel"

echo "-- 3j. THE KERNEL BUG THIS ROUND FOUND"
rc=$(run_case zweizeilen "$TMPD/d2.img" "osum $BASE script=sh /t/kurz.sh" 200 -no-reboot)
Z="$TMPD/zweizeilen.txt"
zn=$(spmax "$Z" sauber 4)
is "behoben: die Maschine kommt sauber herunter" "$rc" "0"
if [ -n "${zn:-}" ] && [ "$zn" -gt 5 ]; then
    ok "fixed: the service was started $zn times and reaped every time"
else bad "fixed: only ${zn:-?} starts -- the measurement is useless like this"; fi
is "und am Ende steht keine Leiche" "$(val "$Z" 'zombies=[0-9]+')" "0"

rc=$(run_case waitfirst "$TMPD/d2.img" "osum waitfirst $BASE script=sh /t/kurz.sh" 200 -no-reboot)
WF="$TMPD/waitfirst.txt"
wn=$(spmax "$WF" sauber 4)
if [ -n "${wn:-}" ] && [ "$wn" -le 2 ]; then
    ok "NEGATIVE waitfirst: the same service stops at $wn starts (fixed: $zn)"
else bad "NEGATIVE waitfirst does not hold: ${wn:-?} starts against $zn"; fi
is "und er meldet sich weiter als 'running', obwohl er tot ist" \
   "$(sp "$WF" sauber 2 tail)" "running"
wr=$(val "$WF" 'init: reaped=[0-9]+')
zr=$(val "$Z" 'init: reaped=[0-9]+')
if [ -n "${wr:-}" ] && [ -n "${zr:-}" ] && [ "$wr" -le 2 ] && [ "$zr" -gt "$wr" ]; then
    ok "and init reaped only $wr children in the WHOLE run -- fixed it was $zr"
else bad "the number of reaped children does not separate the two runs (${wr:-?} against ${zr:-?})"; fi

echo "== 4. THE NEGATIVE TEST FOR THE TARGET: the same tree with /etc/ziel=grafik =="
rc=$(run_case grafik "$TMPD/dg.img" "osum $BASE script=sh /t/kurz.sh" 300 -no-reboot)
G="$TMPD/grafik.txt"
has "$G" "init: target=grafik" "das Ziel ist ein anderes"
is "JETZT laeuft der grafische Dienst" "$(sp "$G" fenster 2 head)" "running"
gs=$(spmax "$G" fenster 4)
if [ -n "${gs:-}" ] && [ "$gs" -ge 1 ]; then
    ok "and it was started $gs times -- in the run before it was zero"
else bad "'fenster' wurde auch mit ziel=grafik nicht gestartet"; fi
is "und JETZT steht der konsolen-eigene still" "$(sp "$G" kons 2 head)" "stopped"
is "mit null Starts -- im Lauf davor lief er" "$(spmax "$G" kons 4)" "0"

echo "== 5. shut down and restart =="
rc=$(run_case runter "$TMPD/d0.img" "osum $BASE script=shutdown" 300 -no-reboot)
R="$TMPD/runter.txt"
is "/bin/shutdown: QEMU beendet sich mit 0, also ueber ACPI" "$rc" "0"
has "$R" "init: herunterfahren" "init hat es getan und nicht das Programm selbst"
has "$R" "power: acpi pm1a=" "und zwar ueber die ACPI-Tafel"
hasnot "$R" "shutdown: init antwortet nicht" "init hat rechtzeitig geantwortet"

rc=$(run_case neu "$TMPD/d0.img" "osum $BASE script=reboot" 300 -no-reboot)
N="$TMPD/neu.txt"
is "/bin/reboot: QEMU beendet sich mit 0" "$rc" "0"
has "$N" "init: neustart" "init unterscheidet den Neustart vom Ausschalten"
if grep -qaE 'power: reset (fadt|0xCF9|8042)' "$N"; then
    ok "and the kernel really triggered a RESET: $(grep -aoE 'power: reset [^ ]*' "$N" | tail -1)"
else
    bad "kein 'power: reset ...' im Mitschnitt -- es war kein Neustart"
fi
hasnot "$N" "power: acpi pm1a=" "und KEINE Abschaltung -- die beiden Wege sind getrennt"

echo "-- 5a. THE MOST HONEST PROOF: the machine really comes back"
cp "$TMPD/d0.img" "$TMPD/live-wieder.img"
W="$TMPD/wieder.txt"
: > "$W"
timeout 240 qemu-system-x86_64 -accel "$ACC" $CPU -kernel "$TMPD/k0.img" \
    -m 256 -append "osum $BASE script=reboot" -serial "file:$W" -display none \
    -drive "file=$TMPD/live-wieder.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1 &
qpid=$!
for _ in $(seq 1 240); do
    b=$(grep -ac 'osum: pid1 init' "$W" 2>/dev/null || true)
    [ "${b:-0}" -ge 2 ] && break
    kill -0 "$qpid" 2>/dev/null || break
    sleep 1
done
osum_kill_tree "$qpid"
wait "$qpid" 2>/dev/null
b=$(grep -ac 'osum: pid1 init' "$W" 2>/dev/null || true)
if [ "${b:-0}" -ge 2 ]; then
    ok "the kernel came up $b times -- the restart was a real restart"
else bad "the kernel came up only ${b:-0} times; a 'halt' saehe genauso aus"; fi

echo "== retired viewers =="
rc=$(run_case retired "$TMPD/d4.img" "osum $BASE script=sh /t/retired.sh" 200 -no-reboot)
R="$TMPD/retired.txt"
part() { sed -n "/^--$1--/,/^--$2--/p" "$R" | tr -d '\r'; }
part START BAR | grep -qx 'pins=calc,viewer' && ok "start pins follow the viewer, no duplicate" || bad "start pins: $(part START BAR | head -3)"
part BAR APPS | grep -qx 'pins=explorer,viewer' && ok "task bar pins follow the viewer, no duplicate" || bad "task bar pins: $(part BAR APPS | head -3)"
grep -a 'pdfview.osp' "$R" >/dev/null && bad "the old bundle is still there" || ok "the old bundle is gone"
grep -aq 'old-pdf-rc=0' "$R" && grep -aq 'old-vplay-rc=0' "$R" && ok "the old command names start the successor" || bad "old command names do not run"

echo "== 6. die Gegenproben =="
rc=$(run_case noacpi "$TMPD/d0.img" "osum noacpi $BASE script=shutdown" 300 -no-reboot)
is "GEGENPROBE noacpi: derselbe Lauf endet ueber den Pruefstand (21) statt ueber ACPI (0)" \
   "$rc" "21"

rc=$(run_case keintab "$TMPD/dn.img" "osum $BASE script=id" 300 -no-reboot)
K="$TMPD/keintab.txt"
has "$K" "osum: pid1 init" "GEGENPROBE ohne /etc/inittab: der Kern startet init trotzdem"
has "$K" "init: /etc/inittab missing" "und init sagt, was fehlt, statt still zu enden"
is "und gibt 1 zurueck" "$(val "$K" 'osum: sh exit=[0-9]+')" "1"

rc=$(run_case initsh "$TMPD/d0.img" "osum initsh $BASE script=id" 300 -no-reboot)
I="$TMPD/initsh.txt"
is "DER NOTWEG: mit initsh endet der Lauf wie vor dieser Runde" "$rc" "21"
hasnot "$I" "osum: pid1 init" "und zwar mit /bin/sh statt init"
has "$I" "uid=0 gid=0 euid=0 egid=0" "das System ist damit vollstaendig benutzbar"


echo "-- 3k. eapd on an installed system: no inittab line, the binary alone starts it"
is "control: without /bin/eapd no eapd service appears" "$(sp "$Z" eapd 2 tail)" ""
has "$Z" "init: dienste=2" "control: the two-line inittab stays at two services"
bash tools/mkfsfi/mkfs.sh build "$TMPD/d3.img" $BLOCKS $DIRS $SPEC $DATA \
    "/bin/eapd=$TMPD/true0.elf@755:0:0" \
    "/etc/inittab=$TMPD/inittab2@644:0:0" "/etc/ziel=$TMPD/ziel@644:0:0" >/dev/null 2>&1 \
    && ok "image with /bin/eapd but WITHOUT an eapd line in /etc/inittab" || bad "mkfs.py failed (eapd image)"
rc=$(run_case eapd "$TMPD/d3.img" "osum $BASE script=sh /t/kurz.sh" 200 -no-reboot)
E="$TMPD/eapd.txt"
is "the machine shuts down cleanly" "$rc" "0"
has "$E" "init: dienste=3" "init adds eapd as the third service"
en=$(spmax "$E" eapd 4)
if [ -n "${en:-}" ] && [ "$en" -ge 1 ]; then ok "eapd was started ($en starts)"; else bad "eapd never started"; fi
# ------------------------------------------------------ 7. firnc1

echo "== 7. der zweite Uebersetzer =="
if build_progs 1; then
    ok "firnc1 baut dieselben $(echo $NEU $BASIS | wc -w) Programme"
    SPEC1=""
    for p in $NEU $BASIS; do SPEC1="$SPEC1 /bin/$p=$TMPD/${p}1.elf@755:0:0"; done
    bash tools/mkfsfi/mkfs.sh build "$TMPD/d1.img" $BLOCKS $DIRS $SPEC1 $DATA \
        "/etc/inittab=$TMPD/inittab@644:0:0" \
        "/etc/ziel=$TMPD/ziel@644:0:0" >/dev/null 2>&1
    rc=$(run_case stufe1 "$TMPD/d1.img" "osum $BASE script=sh /t/kurz.sh" 300 -no-reboot)
    S="$TMPD/stufe1.txt"
    is "die Programme von firnc1 fahren dieselbe Maschine herunter" "$rc" "0"
    has "$S" "init: dienste=10" "und ihr init liest dieselbe Tafel"
    is "und schaltet denselben Dienst ab" "$(sp "$S" kaputt 2 tail)" "failed"
else
    bad "firnc1 does not build the programs"
fi

echo
echo "INIT: $pass passed, $fail failed"
[ "$fail" -eq 0 ] || exit 1
exit 0
