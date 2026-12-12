#!/usr/bin/env bash
#
#   bash tools/audio/mischer.sh [ausgabeverzeichnis]
#
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
. tools/lib/firnenv.sh
ULD=kernel/user/user.ld
PROGS="sh echo cat ls play"
OUT=${1:-/root/ton2-mischer}
mkdir -p "$OUT"
ok=0; bad=0
gruen() { ok=$((ok+1)); echo "  OK   $1"; }
rot()   { bad=$((bad+1)); echo "  FAIL $1"; }
num() { local n=$1 v=$2 op=$3 s=$4
  case "$op" in
    ge) [ "${v:-0}" -ge "$s" ] && gruen "$n ($v >= $s)" || rot "$n ($v, erwartet >= $s)";;
    le) [ "${v:-999999}" -le "$s" ] && gruen "$n ($v <= $s)" || rot "$n ($v, erwartet <= $s)";;
    eq) [ "${v:-x}" = "$s" ] && gruen "$n ($v)" || rot "$n ($v, erwartet $s)";;
    lt) [ "${v:-999999}" -lt "$s" ] && gruen "$n ($v < $s)" || rot "$n ($v, erwartet < $s)";;
  esac
}

echo "== bauen =="
bash tools/build-kernel.sh "$OUT/k.mb" > "$OUT/build.txt" 2>&1 \
    || { echo "the kernel does not build:"; tail -20 "$OUT/build.txt"; exit 1; }
as --64 -o "$OUT/crt.o" kernel/user/crt.s 2>/dev/null
for p in $PROGS; do
    "$FIRNC" -o "$OUT/$p.o" "kernel/user/$p.fi" > "$OUT/$p.log" 2>&1 \
        || { echo "$p does not compile"; tail -20 "$OUT/$p.log"; exit 1; }
    ld -T "$ULD" --defsym=USER_ENTRY=_F0.u_start -o "$OUT/$p.elf" \
        "$OUT/crt.o" "$OUT/$p.o" 2>/dev/null || { echo "$p does not link"; exit 1; }
done
bash tools/hda/mkmedia.sh "$OUT/m" > "$OUT/media.txt" 2>&1
SPEC="/bin/"; for p in $PROGS; do SPEC="$SPEC /bin/$p=$OUT/$p.elf"; done
for f in "$OUT"/m/*; do SPEC="$SPEC /$(basename "$f")=$f"; done
SEKT=$(( $(du -cb "$OUT"/m/* "$OUT"/*.elf | tail -1 | cut -f1) * 3 / 2 / 512 + 4096 ))
bash tools/mkfsfi/mkfs.sh build "$OUT/disk.img" "$SEKT" $SPEC > "$OUT/mkfs.txt" 2>&1 \
    || { echo mkfs; tail -5 "$OUT/mkfs.txt"; exit 1; }

HDADEV="-device intel-hda -device hda-duplex,audiodev=snd0"
# name  skript
lauf() {
    local n=$1 cmd=$2
    local aud="-audiodev wav,id=snd0,path=$OUT/$n.wav,out.frequency=48000,out.channels=2,out.format=s16"
    rm -f "$OUT/$n.wav"
    cp "$OUT/disk.img" "$OUT/live-$n.img"
    timeout 600 $QEMU_X86 -kernel "$OUT/k.mb" -m 512 -smp 4 \
        -append "osum nokbd audio nosounds script=$cmd;exit" \
        -serial "file:$OUT/$n.txt" -display none -no-reboot $aud $HDADEV \
        -drive "file=$OUT/live-$n.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    rm -f "$OUT/live-$n.img"
}
w() { grep -oE "$2=-?[0-9]+" "$OUT/$1.chk" | tail -1 | grep -oE '\-?[0-9]+$'; }
# pruef <name> [weitere wavcheck-Argumente]
#
pruef() { local n=$1; shift
    python3 tools/hda/wavcheck.py "$OUT/$n.wav" --hz 440 --zweite 660 \
    --rate 48000 "$@" > "$OUT/$n.chk" 2>&1; sed 's/^/    /' "$OUT/$n.chk"; }

echo
echo "== 1. TWO PROGRAMS AT THE SAME TIME =="
lauf zwei "/bin/play /a4.wav &;/bin/play /b6.wav"
pruef zwei
num "440 Hz ist da"            "$(w zwei p1)"      ge 2000
num "660 Hz ist AUCH da"       "$(w zwei p2)"      ge 2000
num "dazwischen (550 Hz) fast nichts" "$(w zwei pmitte)" le 500
num "keine Luecke"             "$(w zwei gaps)"    eq 0
num "keine Begrenzung noetig"  "$(w zwei max)"     lt 32767
#
sn=$(grep -aoE 'stream: [0-9]+' "$OUT/zwei.txt" | grep -oE '[0-9]+$' \
     | sort -u | tr '\n' ' ')
sc=$(printf '%s' "$sn" | wc -w)
[ "$sc" -ge 2 ] && gruen "zwei VERSCHIEDENE Stroeme ($sn)" \
    || rot "es war nur ein Strom offen ($sn)"

echo
echo "== 2. LAUTSTAERKE JE STROM =="
#
lauf voll  "/bin/play /a4.wav"
pruef voll
lauf leise "/bin/play -v 25 /a4.wav"
pruef leise
mv=$(w voll max); ml=$(w leise max)
num "voller Strom steuert wie die Quelle aus" "$mv" ge 11000
num "auf 25 % gestellt ist die Amplitude ein Viertel" "$ml" le 3600
num "und sie ist nicht null"                          "$ml" ge 2400
num "keine Luecke"  "$(w leise gaps)" eq 0
echo "    (full max=$mv, at 25 % max=$ml -- a quarter is expected)"

echo
echo "== 3. ONE STREAM TO ZERO, THE OTHER KEEPS PLAYING =="
lauf stumm "/bin/play -v 0 /a4.wav &;/bin/play /b6.wav"
pruef stumm --bis-ms 4800
num "der stummgestellte Ton ist WEG" "$(w stumm p1)" le 300
num "der andere spielt weiter"       "$(w stumm p2)" ge 2000
num "und er steht in voller Aussteuerung" "$(w stumm max)" ge 11000

echo
echo "== 4. DER MASTER =="
#
lauf master "/bin/play -m 50 /a4.wav &;/bin/play /b6.wav"
pruef master --bis-ms 4800
mm=$(w master max); mz=$(w zwei max)
num "der Master senkt die Aussteuerung deutlich" "$mm" le 14000
num "aber er macht nicht still"                  "$mm" ge 4000
num "beide Toene sind weiter da (440)" "$(w master p1)" ge 400
num "beide Toene sind weiter da (660)" "$(w master p2)" ge 400
num "keine Luecke"                     "$(w master gaps)" eq 0
echo "    (without master max=$mz, with master 50 % max=$mm)"

echo
echo "== 5. SAETTIGUNG STATT UMLAUF =="
lauf clip "/bin/play /a5.wav &;/bin/play /b5.wav"
pruef clip --bis-ms 1800
num "die Ausgabe steht FLACH bei 32767" "$(w clip max)" ge 32000
num "und kippt NICHT ans andere Ende"   "$(w clip min)" le -32000
cl=$(grep -aoE 'begrenzt: *[0-9]+' "$OUT/clip.txt" | tail -1 | grep -oE '[0-9]+$')
echo "    (der Kern meldet begrenzte Abtastwerte: ${cl:-?})"

echo
echo "== 6. SYSTEMKLANG NEBEN DER MUSIK =="
n=klang
aud="-audiodev wav,id=snd0,path=$OUT/$n.wav,out.frequency=48000,out.channels=2,out.format=s16"
rm -f "$OUT/$n.wav"; cp "$OUT/disk.img" "$OUT/live-$n.img"
timeout 600 $QEMU_X86 -kernel "$OUT/k.mb" -m 512 -smp 4 \
    -append "osum nokbd audio sounds script=/bin/play -k 60 /a4.wav;exit" \
    -serial "file:$OUT/$n.txt" -display none -no-reboot $aud $HDADEV \
    -drive "file=$OUT/live-$n.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
rm -f "$OUT/live-$n.img"
pruef klang
num "die Musik laeuft durch"  "$(w klang p1)"   ge 2000
num "ohne Luecke"             "$(w klang gaps)" eq 0
#
python3 - "$OUT/klang.wav" > "$OUT/klangf.txt" 2>&1 <<'PYEOF'
import wave, array, math, sys
w = wave.open(sys.argv[1]); fr = w.getframerate(); nch = w.getnchannels()
d = array.array('h'); d.frombytes(w.readframes(w.getnframes()))
L = list(d[0::nch])
def g(seg, f):
    k = 2 * math.pi * f / fr; re = im = 0.0
    for i, v in enumerate(seg):
        re += v * math.cos(k * i); im += v * math.sin(k * i)
    return math.hypot(re, im) / max(1, len(seg))
W = fr // 20
w880 = [(g(L[s:s + W], 880), s * 1000 // fr) for s in range(0, len(L) - W, W)]
w880.sort(reverse=True)
med = sorted(x[0] for x in w880)[len(w880) // 2]
print("tone_max=%d tone_at_ms=%d tone_floor=%d"
      % (w880[0][0], w880[0][1], med))
PYEOF
sed 's/^/    /' "$OUT/klangf.txt"
kf=$(grep -oE 'tone_max=[0-9]+' "$OUT/klangf.txt" | grep -oE '[0-9]+$')
kg=$(grep -oE 'tone_floor=[0-9]+' "$OUT/klangf.txt" | grep -oE '[0-9]+$')
num "der Hinweiston (880 Hz) ist im Stueck zu finden" "${kf:-0}" ge 300
num "und daneben ist bei 880 Hz nichts"               "${kg:-999}" le 20
sy=$(grep -aoE 'systemklaenge: *[0-9]+' "$OUT/$n.txt" | tail -1 | grep -oE '[0-9]+$')
num "der Systemklang ging WIRKLICH durch den Mischer" "${sy:-0}" ge 1

echo
echo "== 7. 44.1 kHz FILE ON THE 48 kHz DEVICE (polyphase converter) =="
lauf ton44 "/bin/play /ton44.wav"
pruef ton44
python3 -I tools/audio/thdn.py "$OUT/ton44.wav" 440 > "$OUT/ton44.thdn" 2>&1
sed 's/^/    /' "$OUT/ton44.thdn"
td=$(grep -oE 'thdn_db=-?[0-9]+' "$OUT/ton44.thdn" | grep -oE '\-?[0-9]+$')
num "the 440 Hz tone is there"            "$(w ton44 p1)" ge 2000
num "no gaps"                             "$(w ton44 gaps)" eq 0
num "THD+N of 44.1 -> 48 kHz below -60 dB" "${td:-0}" lt -60

echo
echo "== ERGEBNIS: $ok gut, $bad beanstandet =="
[ "$bad" -eq 0 ] || exit 1
