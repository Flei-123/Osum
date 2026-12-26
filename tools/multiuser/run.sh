#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/multiuser/run.sh -- MEHRBENUTZERBETRIEB, GEMESSEN (Runde MULTIUSER).
#
# ==================================================================
# WARUM -accel kvm
# ==================================================================
#
# Usage:  bash tools/multiuser/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."

export FIRNLIB="$(pwd)/lib"
. tools/lib/firnenv.sh
ULD=kernel/user/user.ld
BLOCKS=4096

PROGS="sh echo cat id whoami chmod chown su passwd login init sleep mut"

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
[ -n "${KEEP_TMPD:-}" ] && trap - EXIT && echo "TMPD=$TMPD"

pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
hin() { printf '  --    %s\n' "$1"; }
is()  { if [ "$2" = "$3" ]; then ok "$1: $2"; else bad "$1: '$2', erwartet '$3'"; fi; }
has() { grep -qaF "$2" "$1" && ok "$3" || bad "$3 -- '$2' fehlt"; }
hasnot() { grep -qaF "$2" "$1" && bad "$3 -- '$2' steht da und sollte nicht" || ok "$3"; }
mval() { grep -aoE "mut: $2=-?[0-9]+" "$1" | sed -n "${3:-1}p" | grep -oE '\-?[0-9]+$'; }
mlast() { grep -aoE "mut: $2=-?[0-9]+" "$1" | tail -1 | grep -oE '\-?[0-9]+$'; }
muval() { grep -aoE "^mu: .*" "$1" | tail -1 \
    | grep -oE "(^| )$2=[0-9]+" | tail -1 | grep -oE '[0-9]+$'; }

[ -x "$FIRNC" ] || { echo "firnc0 missing: $FIRNC"; exit 1; }
if ! command -v qemu-system-x86_64 >/dev/null 2>&1; then
    echo "MULTIUSER: skipped, qemu-system-x86_64 missing"
    exit 0
fi

ACCEL=""
KVM=0
if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    ACCEL="-accel kvm -cpu host"
    KVM=1
fi

# ------------------------------------------------------------- 1. bauen

echo "== 1. build, the memory map and THE CALL NUMBERS =="

bash tools/build-kernel.sh "$TMPD/k0.img" --stufe 0 > "$TMPD/b0.txt" 2>&1 \
    && ok "firnc0 builds the kernel with traverse permission and supplementary groups" \
    || { bad "firnc0 does not build the kernel"; sed 's/^/        /' "$TMPD/b0.txt" | head -12; }
[ -f "$TMPD/k0.img" ] || { echo "MULTIUSER: $pass passed, $((fail+1)) failed"; exit 1; }

as --64 -o "$TMPD/crt.o" kernel/user/crt.s 2>/dev/null || bad "crt.s does not compile"
rc=0
for p in $PROGS; do
    "$FIRNC" "kernel/user/$p.fi" -o "$TMPD/$p.o" >"$TMPD/e$p" 2>&1 || {
        bad "firnc0 does not compile $p.fi"
        sed 's/^/        /' "$TMPD/e$p" | head -6; rc=1; continue; }
    ld -T "$ULD" --defsym=USER_ENTRY="_F0.u_start" \
        -o "$TMPD/$p.elf" "$TMPD/crt.o" "$TMPD/$p.o" 2>/dev/null || {
        bad "ld scheitert an $p"; rc=1; continue; }
    strip --strip-all "$TMPD/$p.elf"
done
[ "$rc" = 0 ] && ok "firnc0 baut $(echo $PROGS | wc -w) Programme in Ring 3" \
              || bad "not all programs built"

undef=""
for p in mut login su passwd id; do
    u=$(nm -u "$TMPD/$p.elf" 2>/dev/null | awk '{print $NF}' | sed '/^$/d')
    [ -n "$u" ] && undef="$undef $p:$u"
done
[ -z "$undef" ] && ok "no program of this round has an undefined symbol" \
               || bad "undefinierte Symbole:$undef"

if python3 tools/kernel/memmap.py kernel > "$TMPD/karte.txt" 2>&1; then
    ok "$(tail -1 "$TMPD/karte.txt")"
else
    bad "der Kartenpruefer schlaegt an"; sed 's/^/        /' "$TMPD/karte.txt" | head -8
fi
grep -q '"MU"' tools/kernel/memmap.py \
    && ok "the range of this round (MU_OFF) is in the memory map" \
    || bad "MU_OFF missing in tools/kernel/memmap.py"

if python3 tools/kernel/syscalls.py > "$TMPD/sys.txt" 2>&1; then
    ok "$(tail -1 "$TMPD/sys.txt")"
else
    bad "die Aufrufnummern kollidieren"; sed 's/^/        /' "$TMPD/sys.txt"
fi
for n in "SYS_GETGROUPS 115" "SYS_SETGROUPS 116" "SYS_OSUM_MUSTAT 1200"; do
    set -- $n
    a=$(grep -oE "^const $1: u64 = [0-9]+" <(bash tools/structure/srcview.sh kernel/sys/sys.fi) | grep -oE '[0-9]+$')
    b=$(grep -oE "^const $1: u64 = [0-9]+" lib/libc/kcall.fi | grep -oE '[0-9]+$')
    if [ "$a" = "$2" ] && [ "$b" = "$2" ]; then
        ok "$1 = $2 in the kernel AND in libc"
    else
        bad "$1: Kernel '$a', libc '$b', erwartet '$2'"
    fi
done
mkdir -p "$TMPD/kol/kernel/sys" "$TMPD/kol/lib/libc" "$TMPD/kol/tools/kernel"
cp -r kernel/sys/sys.fi kernel/sys/sys "$TMPD/kol/kernel/sys/"
cp lib/libc/kcall.fi "$TMPD/kol/lib/libc/"
cp tools/kernel/syscalls.py "$TMPD/kol/tools/kernel/"
sed -i 's/^const SYS_OSUM_MUSTAT: u64 = 1200/const SYS_OSUM_MUSTAT: u64 = 1320/' \
    "$TMPD/kol/kernel/sys/sys.fi" "$TMPD/kol/kernel/sys/sys/"*.fi
grep -q '^const SYS_OSUM_MUSTAT: u64 = 1320' "$TMPD/kol/kernel/sys/sys.fi" "$TMPD/kol/kernel/sys/sys/"*.fi \
    || bad "the control could not place MUSTAT at 1320 at all"
if python3 "$TMPD/kol/tools/kernel/syscalls.py" > "$TMPD/kol.txt" 2>&1; then
    bad "CONTROL: twice 1320 is NOT noticed -- the guard is worthless"
else
    grep -q '1320 ist 2 mal vergeben' "$TMPD/kol.txt" \
        && ok "CONTROL: twice 1320 -- exactly the error of round MERGE -- is noticed" \
        || bad "CONTROL fails, but differently: $(head -1 "$TMPD/kol.txt")"
fi

# ------------------------------------------------------- 2. die Abbilder

echo "== 2. die Abbilder: /etc/passwd, /etc/group, /etc/shadow, /etc/login.conf =="

ITERS=$(grep -oE '^const KOSTEN: u64 = [0-9]+' kernel/user/pw.fi | grep -oE '[0-9]+$')
if [ -n "$ITERS" ]; then
    ok "the cost factor is a number in the source (pw.fi KOSTEN = $ITERS)"
else
    bad "COST missing in kernel/user/pw.fi"; ITERS=8192
fi

python3 - "$TMPD" "$ITERS" <<'PY'
import binascii, hashlib, sys
d, it = sys.argv[1], int(sys.argv[2])
def rec(pw, salt):
    dk = hashlib.pbkdf2_hmac('sha256', pw, salt, it, 32)
    return "$osum1$%d$%s$%s" % (it, binascii.hexlify(salt).decode(),
                                binascii.hexlify(dk).decode())
open(d + "/passwd", "w").write(
    "root:x:0:0:root:/:/bin/sh\n"
    "tester:x:1000:1000:Tester:/home/tester:/bin/sh\n"
    "mara:x:1001:1001:Mara:/home/mara:/bin/sh\n")
open(d + "/group", "w").write(
    "root:x:0:\n"
    "tester:x:1000:\n"
    "mara:x:1001:\n"
    "projekt:x:2000:tester,mara\n"
    "gaeste:x:2001:mara\n")
open(d + "/shadow", "w").write(
    "root:%s:0:0:99999:7:::\n" % rec(b"rootpass", bytes(range(8))) +
    "tester:%s:0:0:99999:7:::\n" % rec(b"geheim12", bytes(range(8, 16))) +
    "mara:%s:0:0:99999:7:::\n" % rec(b"marapass", bytes(range(16, 24))))
open(d + "/pw.txt", "w").write("geheim12\n")
open(d + "/neu.txt", "w").write("geheim12\nneuneu77\nneuneu77\n")
open(d + "/geheim.txt", "w").write("DAS-IST-GEHEIM\n")
open(d + "/offen.txt", "w").write("DAS-IST-OFFEN\n")
open(d + "/plan.txt", "w").write("PROJEKTPLAN\n")
open(d + "/nurroot.txt", "w").write("NUR-ROOT\n")
open(d + "/fueralle.txt", "w").write("FUER-ALLE\n")
open(d + "/login.conf.langsam", "w").write(
    "# die Vorgaben dieser Maschine\nverzoegerung_ms = 1000\nmax_versuche = 3\n")
open(d + "/login.conf.schnell", "w").write(
    "verzoegerung_ms = 200\nmax_versuche = 3\n")
PY

printf '# name:art:befehl\nsh:ctrl:/bin/sh\n' > "$TMPD/inittab"
printf '# name:art:befehl\nlogin:ctrl:/bin/login\n' > "$TMPD/inittab-login"

cat > "$TMPD/alsroot.sh" <<'SCRIPT'
echo ==BEGIN==
id
mut werroot
mut pfad /auf/tief/inhalt.txt /zu/tief/inhalt.txt
mut gruppen /gemeinsam/plan.txt
cat /priv/nurroot.txt
cat /priv/fueralle.txt
mut stat
echo ==END==
SCRIPT

cat > "$TMPD/alstester.sh" <<'SCRIPT'
echo ==BEGIN==
su tester /bin/id < /t/pw.txt
su tester /bin/mut pfad /auf/tief/inhalt.txt /zu/tief/inhalt.txt < /t/pw.txt
su tester /bin/mut gruppen /gemeinsam/plan.txt < /t/pw.txt
su tester /bin/mut werroot < /t/pw.txt
su tester /bin/cat /priv/nurroot.txt < /t/pw.txt
su tester /bin/cat /priv/fueralle.txt < /t/pw.txt
su tester /bin/cat /zu/tief/inhalt.txt < /t/pw.txt
su tester /bin/cat /auf/tief/inhalt.txt < /t/pw.txt
su tester /bin/cat /sys/kernel/mm/transparent_hugepage/enabled < /t/pw.txt
mut stat
echo ==END==
SCRIPT

cat > "$TMPD/dev.sh" <<'SCRIPT'
echo ==BEGIN==
su tester /bin/mut dev < /t/pw.txt
mut dev
mut stat
echo ==END==
SCRIPT

cat > "$TMPD/aendern.sh" <<'SCRIPT'
echo ==BEGIN==
cat /priv/fueralle.txt > /w/kopie.txt
chmod 640 /w/kopie.txt
chown tester:projekt /w/kopie.txt
mut kdf 1024
mut kdf 4096
mut kdf 8192
echo ==END==
SCRIPT

cat > "$TMPD/passwd.sh" <<'SCRIPT'
echo ==BEGIN==
su tester /bin/passwd < /t/neu.txt
echo pwrc=$?
echo ==END==
SCRIPT

SPEC=""
for p in $PROGS; do
    case $p in
        su|passwd) SPEC="$SPEC /bin/$p=$TMPD/${p}.elf@4755:0:0" ;;
        init)      SPEC="$SPEC /sbin/init=$TMPD/${p}.elf@755:0:0" ;;
        *)         SPEC="$SPEC /bin/$p=$TMPD/${p}.elf" ;;
    esac
done
DIRS="/bin/ /sbin/ /etc/ /run/ /proc/ /dev/ /sys/@000:0:0 /t/ /w/@777:0:0
      /home/@755:0:0 /home/tester/@700:1000:1000
      /zu/@700:0:0 /zu/tief/@755:0:0
      /auf/@755:0:0 /auf/tief/@755:0:0
      /geheim/@700:0:0 /gemeinsam/@755:0:0 /priv/@755:0:0"
ETC="/etc/passwd=$TMPD/passwd@644:0:0 /etc/shadow=$TMPD/shadow@600:0:0
     /etc/group=$TMPD/group@644:0:0"
DATA="/t/pw.txt=$TMPD/pw.txt@644:0:0 /t/neu.txt=$TMPD/neu.txt@644:0:0
      /t/alsroot.sh=$TMPD/alsroot.sh@644:0:0
      /t/alstester.sh=$TMPD/alstester.sh@644:0:0
      /t/dev.sh=$TMPD/dev.sh@644:0:0
      /t/aendern.sh=$TMPD/aendern.sh@644:0:0
      /t/passwd.sh=$TMPD/passwd.sh@644:0:0
      /zu/tief/inhalt.txt=$TMPD/geheim.txt@644:0:0
      /auf/tief/inhalt.txt=$TMPD/offen.txt@644:0:0
      /geheim/inhalt.txt=$TMPD/geheim.txt@644:0:0
      /gemeinsam/plan.txt=$TMPD/plan.txt@640:0:2000
      /priv/nurroot.txt=$TMPD/nurroot.txt@600:0:0
      /priv/fueralle.txt=$TMPD/fueralle.txt@644:0:0"

bash tools/mkfsfi/mkfs.sh build "$TMPD/d0.img" $BLOCKS $DIRS $SPEC $ETC $DATA \
    "/etc/inittab=$TMPD/inittab@644:0:0" > "$TMPD/mkfs.txt" 2>&1 \
    && ok "mkfs.py builds the image of this round" \
    || { bad "mkfs.py failed"; sed 's/^/        /' "$TMPD/mkfs.txt" | head -6; }
bash tools/mkfsfi/mkfs.sh build "$TMPD/dl.img" $BLOCKS $DIRS $SPEC $ETC $DATA \
    "/etc/inittab=$TMPD/inittab-login@644:0:0" \
    "/etc/login.conf=$TMPD/login.conf.langsam@644:0:0" >/dev/null 2>&1
bash tools/mkfsfi/mkfs.sh build "$TMPD/df.img" $BLOCKS $DIRS $SPEC $ETC $DATA \
    "/etc/inittab=$TMPD/inittab-login@644:0:0" \
    "/etc/login.conf=$TMPD/login.conf.schnell@644:0:0" >/dev/null 2>&1
{ [ -f "$TMPD/dl.img" ] && [ -f "$TMPD/df.img" ]; } \
    && ok "and two login images that differ ONLY in /etc/login.conf" \
    || bad "the login images are missing"

m=$(bash tools/mkfsfi/mkfs.sh meta "$TMPD/d0.img" /etc/group)
is "/etc/group liegt im Abbild und darf jeder lesen" "$m" "/etc/group 644 0 0"
m=$(bash tools/mkfsfi/mkfs.sh meta "$TMPD/d0.img" /etc/shadow)
is "/etc/shadow gehoert root und traegt 0o600" "$m" "/etc/shadow 600 0 0"
m=$(bash tools/mkfsfi/mkfs.sh meta "$TMPD/d0.img" /zu)
is "das verschlossene Verzeichnis traegt 0o700 root:root" "$m" "/zu 700 0 0"
m=$(bash tools/mkfsfi/mkfs.sh meta "$TMPD/d0.img" /zu/tief)
is "das Verzeichnis DARIN traegt 0o755 -- es ist nicht das, was schuetzt" \
   "$m" "/zu/tief 755 0 0"
m=$(bash tools/mkfsfi/mkfs.sh meta "$TMPD/d0.img" /zu/tief/inhalt.txt)
is "und die Datei ganz unten traegt 0o644 -- sie schuetzt gar nichts" \
   "$m" "/zu/tief/inhalt.txt 644 0 0"
m=$(bash tools/mkfsfi/mkfs.sh meta "$TMPD/d0.img" /gemeinsam/plan.txt)
is "die Projektdatei gehoert root und der Gruppe 2000, 0o640" \
   "$m" "/gemeinsam/plan.txt 640 0 2000"

# --------------------------------------------------------- die Laeufe

RC=0
DAUER=0
run_case() {
    local name=$1 img=$2 app=$3 limit=${4:-300}
    cp "$img" "$TMPD/live-$name.img"
    local s=$(date +%s%3N)
    timeout "$limit" qemu-system-x86_64 $ACCEL \
        -kernel "$TMPD/k0.img" -m 256 \
        -append "$app" -serial "file:$TMPD/$name.txt" -display none -no-reboot \
        -drive "file=$TMPD/live-$name.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    RC=$?
    DAUER=$(( $(date +%s%3N) - s ))
}
run_tcg() {
    local name=$1 img=$2 app=$3 limit=${4:-900}
    cp "$img" "$TMPD/live-$name.img"
    timeout "$limit" qemu-system-x86_64 -kernel "$TMPD/k0.img" -m 256 \
        -append "$app" -serial "file:$TMPD/$name.txt" -display none -no-reboot \
        -drive "file=$TMPD/live-$name.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    RC=$?
}

BASIS="nokbd nosched noproc nofs noring3 vfs"

echo "== 3. the cost factor, MEASURED (not copied) =="
if [ "$KVM" = 1 ]; then
    ok "/dev/kvm is there -- the compute-heavy runs go on the REAL CPU"
else
    hin "kein /dev/kvm: alles laeuft unter TCG, also langsamer"
fi

run_case kdf "$TMPD/d0.img" "osum $BASIS murun script=sh /t/aendern.sh"
rc=$RC
F="$TMPD/kdf.txt"
is "der Lauf endet ueber ACPI (0), nicht ueber den Pruefstand (21)" "$rc" "0"
us1024=$(mval "$F" us 1)
us4096=$(mval "$F" us 2)
us8192=$(mval "$F" us 3)
ps=$(mval "$F" rundenps 3)
if [ -n "${us8192:-}" ] && [ "${us8192:-0}" -gt 100000 ]; then
    ok "ONE check with $ITERS rounds takes measurable time: ${us8192} us"
else
    bad "the check takes no measurable time (${us8192:-?} us)"
fi
#
#     Runden     us      Runden/s
#       512    13456      38049
#      1024    27614      37082
#      2048    54573      37527
#      4096   113851      35976
#      8192   475210      17238
#     16384   707006      23173
#
if [ -n "${us1024:-}" ] && [ "${us1024:-0}" -gt 0 ] && [ -n "${us4096:-}" ]; then
    v=$(( us4096 * 100 / us1024 ))
    if [ "$v" -ge 300 ] && [ "$v" -le 500 ]; then
        ok "four times as many rounds cost four times as much time (${v}/100, 1024 against 4096) -- the number WORKS"
    else
        bad "the ratio is wrong: ${us1024} us to ${us4096} us (${v}/100)"
        echo "        all mut lines of this run:"
        grep -aoE "mut: [a-z]+=-?[0-9]+" "$F" | sed "s/^/          /"
    fi
else
    bad "the measurement with 2048 rounds is missing"
fi
[ -n "${ps:-}" ] && hin "gemessen: ${ps} PBKDF2-Runden je Sekunde in Ring 3"
hin "daraus folgt der Kostenfaktor $ITERS in kernel/user/pw.fi"

if [ "$KVM" = 1 ]; then
    run_tcg kdftcg "$TMPD/d0.img" "osum $BASIS murun script=sh /t/aendern.sh"
rc=$RC
    G="$TMPD/kdftcg.txt"
    is "derselbe Lauf unter TCG endet ebenso ueber ACPI" "$rc" "0"
    ustcg=$(mval "$G" us 2)
    if [ -n "${ustcg:-}" ] && [ "${us8192:-0}" -gt 0 ]; then
        f=$(( ustcg * 10 / us8192 ))
        ok "and takes ${ustcg} us there instead of ${us8192} us -- KVM is ${f}/10 times faster"
    else
        bad "the TCG measurement is missing"
    fi
fi

# --------------------------------------------- 4. Rechte, root und tester

echo "== 4. the same files, once as root and once as tester =="

run_case root "$TMPD/d0.img" "osum $BASIS murun script=sh /t/alsroot.sh"
rc=$RC
R="$TMPD/root.txt"
is "der Lauf als root endet ueber ACPI" "$rc" "0"
run_case tester "$TMPD/d0.img" "osum $BASIS murun script=sh /t/alstester.sh"
rc=$RC
J="$TMPD/tester.txt"
is "der Lauf als tester endet ueber ACPI" "$rc" "0"

has "$R" "uid=0(root)" "root ist root"
has "$J" "uid=1000(tester)" "und tester ist tester -- su hat die Kennung gewechselt"
has "$R" "NUR-ROOT" "root liest die Datei mit 0o600 root:root"
hasnot "$J" "NUR-ROOT" "tester liest sie NICHT"
has "$R" "FUER-ALLE" "root liest die Datei mit 0o644"
has "$J" "FUER-ALLE" "und tester auch -- der Unterschied sind allein die Rechtebits"

echo "== 5. TRAVERSE PERMISSION: the same content, two ways =="
is "root kommt durch das offene Verzeichnis" "$(mval "$R" pfadauf)" "1"
is "root kommt auch durch das verschlossene (root darf alles)" "$(mval "$R" pfadzu)" "1"
is "tester kommt durch das offene Verzeichnis" "$(mval "$J" pfadauf)" "1"
is "TESTER KOMMT NICHT DURCH /zu -- obwohl /zu/tief 0o755 und die Datei 0o644 traegt" \
   "$(mval "$J" pfadzu)" "0"
hasnot "$J" "DAS-IST-GEHEIM" "und cat bekommt den Inhalt auch nicht"
has "$J" "DAS-IST-OFFEN" "durch /auf/tief dagegen schon -- derselbe Text, anderer Weg"
hasnot "$J" "cat: /geheim/inhalt.txt" "und die EINE Ebene (/geheim, 0o700) hielt schon vor dieser Runde"
has "$J" "madvise [never]" "a mounted file system is reachable although the directory under it has mode 000"
w=$(muval "$J" walks)
wd=$(muval "$J" walkdeny)
if [ "${w:-0}" -gt 10 ]; then ok "the kernel checked $w paths for traverse permission"
else bad "only ${w:-0} path checks -- nobody is running there"; fi
if [ "${wd:-0}" -gt 0 ]; then ok "and $wd of them rejected"
else bad "not a single rejection -- the path check always says yes"; fi

run_case nowalk "$TMPD/d0.img" "osum $BASIS murun nowalk script=sh /t/alstester.sh"
rc=$RC
N="$TMPD/nowalk.txt"
is "GEGENPROBE nowalk: tester kommt jetzt an /zu/tief/inhalt.txt heran" \
   "$(mval "$N" pfadzu)" "1"
has "$N" "DAS-IST-GEHEIM" "GEGENPROBE nowalk: der Inhalt steht wirklich da -- das war der Zustand VOR dieser Runde"
wd=$(muval "$N" walkdeny)
if [ "${wd:-0}" -gt 0 ]; then
    ok "and the counter is still at $wd -- it counts, but has no effect"
else bad "with nowalk it does not even count any more"; fi

echo "== 6. ZUSATZGRUPPEN: /etc/group, getgroups, setgroups =="
is "root hat keine Zusatzgruppen (die Bootaufgabe erbt keine)" \
   "$(mval "$R" ngrps)" "0"
is "tester hat GENAU EINE -- projekt, aus /etc/group" "$(mval "$J" ngrps)" "1"
is "und sie ist die 2000" "$(mval "$J" grp)" "2000"
is "TESTER OEFFNET DIE DATEI 0o640 root:projekt -- ueber die NEBENgruppe" \
   "$(mval "$J" grpopen)" "1"
has "$J" "groups=2000(projekt)" "id nennt sie mit Namen aus /etc/group"
is "setgroups als GEWOEHNLICHER Benutzer ist -EPERM und nicht 0" \
   "$(mval "$J" setgrps)" "-1"
is "als root gelingt es" "$(mval "$R" setgrps)" "0"
g=$(muval "$J" grphits)
if [ "${g:-0}" -gt 0 ]; then ok "$g accesses were allowed by a SUPPLEMENTARY group"
else bad "no supplementary group ever took effect"; fi

run_case nogroups "$TMPD/d0.img" "osum $BASIS murun nogroups script=sh /t/alstester.sh"
rc=$RC
NG="$TMPD/nogroups.txt"
is "GEGENPROBE nogroups: dieselbe Datei bleibt fuer tester zu" \
   "$(mval "$NG" grpopen)" "0"
is "und die Liste steht trotzdem da -- gesetzt wird, nur nicht beachtet" \
   "$(mval "$NG" ngrps)" "1"

echo "== 7. setuid FROM tester TO root =="
is "tester ist tester" "$(mval "$J" uid)" "1000"
is "setuid(0) ist -EPERM und nicht 0" "$(mval "$J" setroot)" "-1"
is "setgid(0) ebenso" "$(mval "$J" setgroot)" "-1"
is "GEGENPROBE: als root gelingt dasselbe setuid(0)" "$(mval "$R" setroot)" "0"

echo "== 8. the permissions via the VFS layer (/dev, /proc) =="
run_case dev "$TMPD/d0.img" "osum $BASIS murun script=sh /t/dev.sh"
rc=$RC
D="$TMPD/dev.txt"
is "der Lauf endet ueber ACPI" "$rc" "0"
is "TESTER DARF /dev/hda NICHT BESCHREIBEN -- vor dieser Runde fragte open_vfs gar nicht" \
   "$(mval "$D" devwrite 1)" "0"
is "root darf es (0o644 root)" "$(mval "$D" devwrite 2)" "1"
is "tester darf /dev/null beschreiben (0o666)" "$(mval "$D" nullwrite 1)" "1"
is "und /proc/meminfo lesen (0o444)" "$(mval "$D" procread 1)" "1"
n=$(muval "$D" nodechk)
if [ "${n:-0}" -gt 0 ]; then ok "$n permission questions went through the VFS layer"
else bad "the VFS layer never asked"; fi

echo "== 9. chmod and chown take effect -- read back FROM THE IMAGE =="
m=$(bash tools/mkfsfi/mkfs.sh meta "$TMPD/live-kdf.img" /w/kopie.txt)
is "chmod 640 und chown tester:projekt stehen im Inode" \
   "$m" "/w/kopie.txt 640 1000 2000"

echo "== 10. the login: right, wrong, and how long it waits =="
run_case login "$TMPD/dl.img" \
    "osum $BASIS script=tester;geheim12;id;whoami;exit"
rc=$RC
L="$TMPD/login.txt"
OKDAUER=$DAUER
is "der Lauf endet ueber ACPI" "$rc" "0"
has "$L" "osum login: " "init startet /bin/login, und es fragt nach dem Namen"
has "$L" "willkommen tester" "das RICHTIGE Passwort laesst herein"
has "$L" "uid=1000(tester) gid=1000 euid=1000(tester) egid=1000" \
    "die Shell dahinter laeuft als tester"
has "$L" "groups=2000(projekt)" "MIT den Zusatzgruppen -- login ruft initgroups"
hasnot "$L" "Login incorrect" "kein Fehlversuch dabei"

run_case loginbad "$TMPD/dl.img" \
    "osum $BASIS script=tester;falsch99;tester;falsch99;tester;falsch99"
rc=$RC
B="$TMPD/loginbad.txt"
BADDAUER=$DAUER
has "$B" "Login incorrect" "das FALSCHE Passwort wird abgewiesen"
hasnot "$B" "willkommen tester" "und niemand kommt herein"
w1=$(grep -aoE 'login: wait [0-9]+ ms' "$B" | sed -n 1p | grep -oE '[0-9]+')
w2=$(grep -aoE 'login: wait [0-9]+ ms' "$B" | sed -n 2p | grep -oE '[0-9]+')
w3=$(grep -aoE 'login: wait [0-9]+ ms' "$B" | sed -n 3p | grep -oE '[0-9]+')
is "nach dem ersten Fehlversuch wartet login" "${w1:-fehlt}" "1000"
is "nach dem zweiten doppelt so lang" "${w2:-fehlt}" "2000"
is "nach dem dritten wieder doppelt" "${w3:-fehlt}" "4000"
g1=$(grep -aoE 'login: waited [0-9]+ ms' "$B" | sed -n 1p | grep -oE '[0-9]+')
g3=$(grep -aoE 'login: waited [0-9]+ ms' "$B" | sed -n 3p | grep -oE '[0-9]+')
if [ -n "${g1:-}" ] && [ "${g1:-0}" -ge 900 ]; then
    ok "and the clock OF THE MACHINE confirms it: requested 1000 ms, actually waited ${g1} ms (lower bound -- under KVM it also counts the time the vCPU did not run)"
else
    bad "login says 1000 ms and waited ${g1:-0} ms -- nobody slept there"
fi
if [ -n "${g3:-}" ] && [ "${g3:-0}" -ge 3600 ]; then
    ok "beim dritten Mal: gefordert 4000 ms, wirklich gewartet ${g3} ms"
else
    bad "beim dritten Mal gefordert 4000 ms, gewartet ${g3:-0} ms"
fi
d=$(( BADDAUER - OKDAUER ))
if [ "$d" -ge 6000 ]; then
    ok "and the whole run takes correspondingly longer: ${BADDAUER} ms against ${OKDAUER} ms"
else
    bad "three failed attempts took only ${d} ms longer (${BADDAUER} against ${OKDAUER})"
fi

run_case loginfast "$TMPD/df.img" \
    "osum $BASIS script=tester;falsch99;tester;falsch99;tester;falsch99"
rc=$RC
S="$TMPD/loginfast.txt"
FASTDAUER=$DAUER
f1=$(grep -aoE 'login: wait [0-9]+ ms' "$S" | sed -n 1p | grep -oE '[0-9]+')
f3=$(grep -aoE 'login: wait [0-9]+ ms' "$S" | sed -n 3p | grep -oE '[0-9]+')
is "mit verzoegerung_ms=200 in /etc/login.conf wartet login 200 ms" "${f1:-fehlt}" "200"
is "und beim dritten Mal 800 -- dieselbe Verdopplung, andere Basis" "${f3:-fehlt}" "800"
#
h1=$(grep -aoE 'login: waited [0-9]+ ms' "$S" | sed -n 1p | grep -oE '[0-9]+')
if [ -n "${h1:-}" ] && [ "${h1:-0}" -ge 180 ]; then
    ok "and the clock of the machine confirms: requested 200 ms, actually waited ${h1} ms"
else
    bad "with verzoegerung_ms=200 only ${h1:-0} ms were waited"
fi
d=$(( BADDAUER - FASTDAUER ))
hin "der ganze Lauf: ${FASTDAUER} ms gegen ${BADDAUER} ms, also ${d} ms kuerzer"

echo "== 11. passwd: via an intermediate file, /etc/shadow stays 0o600 root =="
run_case pw "$TMPD/d0.img" "osum $BASIS script=sh /t/passwd.sh"
rc=$RC
P="$TMPD/pw.txt"
has "$P" "passwd: set for tester" "passwd meldet Erfolg"
bash tools/mkfsfi/mkfs.sh cat "$TMPD/live-pw.img" /etc/shadow > "$TMPD/shadow.neu" 2>&1
python3 - "$TMPD/shadow.neu" <<'PY' > "$TMPD/pwcheck.txt" 2>&1
import binascii, hashlib, sys
raw = open(sys.argv[1], "rb").read()
rec = ""
for l in raw.decode("latin1").splitlines():
    f = l.split(":")
    if len(f) > 1 and f[0] == "tester":
        rec = f[1]
if not rec.startswith("$osum1$"):
    print("no osum1 entry: %r" % rec[:40]); raise SystemExit
_, _, it, salt, dk = rec.split("$", 4)
neu = binascii.hexlify(hashlib.pbkdf2_hmac(
    "sha256", b"neuneu77", binascii.unhexlify(salt), int(it), 32)).decode()
alt = binascii.hexlify(hashlib.pbkdf2_hmac(
    "sha256", b"geheim12", binascii.unhexlify(salt), int(it), 32)).decode()
print("klartext" if b"neuneu77" in raw else "keinklartext")
print("runden %s" % it)
print("salzlaenge %d" % (len(salt) // 2))
print("neu %s" % ("stimmt" if dk == neu else "STIMMT NICHT"))
print("alt %s" % ("stimmt" if dk == alt else "stimmt nicht"))
PY
grep -q '^keinklartext' "$TMPD/pwcheck.txt" \
    && ok "the password is NOT in plain text in /etc/shadow" \
    || bad "the password is in plain text in /etc/shadow"
grep -q "^runden $ITERS$" "$TMPD/pwcheck.txt" \
    && ok "the new entry carries the cost factor of this round ($ITERS)" \
    || bad "the round count does not match: $(grep '^runden' "$TMPD/pwcheck.txt" || true)"
grep -q '^salzlaenge 8' "$TMPD/pwcheck.txt" \
    && ok "and eight octets of salt from getrandom" \
    || bad "the salt length is wrong"
grep -q '^neu stimmt' "$TMPD/pwcheck.txt" \
    && ok "PYTHON computes the same value -- it really is PBKDF2-HMAC-SHA256" \
    || bad "Python arrives at a different value"
grep -q '^alt stimmt nicht' "$TMPD/pwcheck.txt" \
    && ok "CONTROL: the OLD password gives a different value" \
    || bad "old and new password give the same value"
m=$(bash tools/mkfsfi/mkfs.sh meta "$TMPD/live-pw.img" /etc/shadow)
is "und /etc/shadow gehoert weiter root und traegt 0o600" "$m" "/etc/shadow 600 0 0"
bash tools/mkfsfi/mkfs.sh list "$TMPD/live-pw.img" > "$TMPD/liste.txt" 2>&1
if grep -q 'shadow.neu\|shadow.alt' "$TMPD/liste.txt"; then
    bad "an intermediate file is still there: $(grep -o 'shadow\.[a-z]*' "$TMPD/liste.txt" | tr '\n' ' ')"
else
    ok "no intermediate file is left behind -- the four steps add up"
fi

echo
echo "MULTIUSER: $pass passed, $fail failed"
[ "$fail" -eq 0 ] || exit 1
exit 0
