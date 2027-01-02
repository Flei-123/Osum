#!/usr/bin/env bash
#
# Benutzung:  bash tools/fsrobust/run.sh
set -uo pipefail
OSUM_ACCEL_STILL=${OSUM_ACCEL_STILL:-0} . "$(dirname "${BASH_SOURCE[0]}")/../lib/qemu.sh"   # $QEMU_X86
cd "$(dirname "$0")/../.."

export FIRNLIB="$(pwd)/lib"
. tools/lib/firnenv.sh
ULD=kernel/user/user.ld
PROGS="sh ls cat echo rm df touch mkdir sleep fsrlim fsrw fsrv fsrord fsck"
#
LAEUFE=${FSR_LAEUFE:-40}
PAR=${FSR_PAR:-4}

TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT

pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
num() { # name wert op erwartet
    local name=$1 wert=$2 op=$3 want=$4
    if [ -z "$wert" ]; then bad "$name: no number found (expected $op $want)"; return; fi
    if [ "$wert" -"$op" "$want" ] 2>/dev/null; then ok "$name: $wert"
    else bad "$name: $wert, erwartet $op $want"; fi
}
val() { tr -d '\000' < "$1" 2>/dev/null | grep -a "^$2: $3 = " | head -1 | sed 's/.* = //'; }

[ -x "$FIRNC" ] || { echo "firnc0 missing: $FIRNC"; exit 1; }
if ! command -v qemu-system-x86_64 >/dev/null 2>&1; then
    echo "FSROBUST: skipped, qemu-system-x86_64 missing"
    exit 0
fi

echo "== 1. bauen =="
bash tools/build-kernel.sh "$TMPD/k.mb" >"$TMPD/build.txt" 2>&1 \
    && ok "Kern gebaut ($(stat -c%s "$TMPD/k.mb") Oktette)" \
    || { bad "the kernel cannot be built"; tail -8 "$TMPD/build.txt" | sed 's/^/        /';
         echo "FSROBUST: $pass bestanden, $fail gescheitert"; exit 1; }
export FSR_KERNEL="$TMPD/k.mb"

as --64 -o "$TMPD/crt.o" kernel/user/crt.s 2>/dev/null || bad "crt.s"
for p in $PROGS; do
    "$FIRNC" "kernel/user/$p.fi" -o "$TMPD/$p.o" >"$TMPD/e$p" 2>&1 \
        || { bad "$p.fi does not compile"; sed 's/^/        /' "$TMPD/e$p" | head -6; }
    ld -T "$ULD" --defsym=USER_ENTRY="_F0.u_start" \
        -o "$TMPD/$p.elf" "$TMPD/crt.o" "$TMPD/$p.o" 2>/dev/null
    strip --strip-all "$TMPD/$p.elf" 2>/dev/null
done
ok "$(echo $PROGS | wc -w) Programme gebaut, darunter /bin/fsck"

SPEC="/bin/ /tmp/ /dev/ /proc/"
for p in $PROGS; do SPEC="$SPEC /bin/$p=$TMPD/$p.elf"; done
bash tools/mkfsfi/mkfs.sh build "$TMPD/j.img" 65536 --v3 --inodes=1024 \
    --journal --time=1780000000 $SPEC > "$TMPD/mkj.txt" 2>&1 \
    || bad "mkfs mit Journal"
sed 's/^/        /' "$TMPD/mkj.txt"
grep -qa 'jstart=529 jblocks=522' "$TMPD/mkj.txt" \
    && ok "the journal area lies between inode table and data (522 blocks)" \
    || bad "the journal area is not where it should be"
bash tools/mkfsfi/mkfs.sh build "$TMPD/nj.img" 65536 --v3 --inodes=1024 \
    --time=1780000000 $SPEC >/dev/null 2>&1 || bad "mkfs without journal"

lauf() { # abbild anhang ausgabe [zeitlimit]
    local img=$1 app=$2 out=$3 t=${4:-600}
    timeout "$t" $QEMU_X86 -kernel "$TMPD/k.mb" -m 512 \
        -append "osum vfs nokbd $app" \
        -serial "file:$out" -display none -no-reboot \
        -drive "file=$img,format=raw,if=ide,index=0,cache=directsync" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    return $?
}

if [ -z "${FSR_SKIP_LIMITS:-}" ]; then
echo
echo "== 2. die Grenzen, in Ring 3 gemessen =="
bash tools/mkfsfi/mkfs.sh build "$TMPD/lim.img" 262144 --v3 --inodes=256 \
    --time=1780000000 $SPEC >/dev/null 2>&1
cp --sparse=always "$TMPD/lim.img" "$TMPD/lim-live.img"
lauf "$TMPD/lim-live.img" "script=fsrlim file;exit" "$TMPD/lim.txt" 900
rc=$?
[ "$rc" -eq 21 ] && ok "the kernel shut itself down (exit 21)" \
                 || bad "QEMU exit $rc, erwartet 21"
num "groesster Blockindex einer Datei" "$(val "$TMPD/lim.txt" fsrlim maxidx)" eq 17043527
num "groesste Datei in Oktetten" "$(val "$TMPD/lim.txt" fsrlim maxfile)" eq 8726286336
num "EIN Block weiter geht es NICHT" "$(val "$TMPD/lim.txt" fsrlim over)" eq 0

FSR_PROGS="$PROGS" python3 - "$TMPD" <<'PY' > "$TMPD/gross.txt" 2>&1
import sys, os
sys.path.insert(0, "tools/osum")
import mkfs
t = sys.argv[1]
fs = mkfs.Fs(262144, mkfs.OFS_V3, 20000, 1780000000, 0)
fs.format()
for d in ("/tmp", "/bin", "/dev", "/proc", "/gross"):
    fs.mkdir(d)
for p in os.environ["FSR_PROGS"].split():
    fs.addfile("/bin/" + p, open(os.path.join(t, p + ".elf"), "rb").read())
fs.addfile("/gross/f0000000", b"hallo")
for i in range(1, 12000):
    fs.link("/gross/f%07d" % i, "/gross/f0000000")
gr = fs.resolve("/gross")
print("gross: eintraege=%d groesse=%d"
      % (fs.dir_entries(gr), fs.iget(gr, mkfs.I_SIZE)))
with open(os.path.join(t, "gross.img"), "wb") as f:
    f.write(fs.d)
    f.seek(fs.blocks * 512 - 1)
    f.write(b"\0")
PY
sed 's/^/        /' "$TMPD/gross.txt"
gr_gr=$(grep -oa 'groesse=[0-9]*' "$TMPD/gross.txt" | cut -d= -f2)
num "das Verzeichnis liegt hinter der doppelt indirekten Stufe" \
    "${gr_gr:-0}" gt 2134016
lauf "$TMPD/gross.img" "script=fsrlim gross;exit" "$TMPD/grossl.txt" 900
num "alle Eintraege kamen ueber getdents zurueck" \
    "$(val "$TMPD/grossl.txt" fsrlim dents)" eq 12002
num "und der LETZTE Name liess sich oeffnen" \
    "$(val "$TMPD/grossl.txt" fsrlim dlast)" eq 1
fi

echo
echo "== 3. the power failure: $LAEUFE kills with SIGKILL =="
echo "        (QEMU is killed with -9 in the middle of writing; the"
echo "         disk runs with cache=directsync, otherwise the host's"
echo "         page cache would survive the kill and nothing would be"
echo "         gemessen.)"
mkdir -p "$TMPD/runs"
seq 1 "$LAEUFE" | xargs -P "$PAR" -I{} sh -c \
    "bash tools/fsrobust/crash.sh $TMPD/j.img $TMPD/runs {} '' 2>&1" \
    > "$TMPD/crash.log" 2>&1
sort -t= -k2 -n "$TMPD/crash.log" | sed 's/^/        /'
n_l=$(grep -c '^lauf=' "$TMPD/crash.log")
n_s=$(grep '^lauf=' "$TMPD/crash.log" | grep -c 'schaeden=[1-9]')
n_f=$(grep '^lauf=' "$TMPD/crash.log" | grep -c 'fsck=[1-9]')
n_w=$(grep '^lauf=' "$TMPD/crash.log" | grep -c 'wirt=[1-9]')
n_b=$(grep '^lauf=' "$TMPD/crash.log" | grep -vc 'rc2=21')
num "Laeufe durchgefuehrt" "$n_l" eq "$LAEUFE"
num "Laeufe, die danach NICHT mehr hochkamen" "$n_b" eq 0
num "BESCHAEDIGTE FAELLE (Ring 3)" "$n_s" eq 0
num "BESCHAEDIGTE FAELLE (fsck)" "$n_f" eq 0
num "BESCHAEDIGTE FAELLE (Wirt)" "$n_w" eq 0

echo
echo "== 3a. ordered data: $LAEUFE kills against its promises =="
mkdir -p "$TMPD/ordruns"
seq 1 "$LAEUFE" | xargs -P "$PAR" -I{} sh -c \
    "bash tools/fsrobust/ordered.sh $TMPD/j.img $TMPD/ordruns {} 2>&1" \
    > "$TMPD/ordered.log" 2>&1
grep -v '^run=' "$TMPD/ordered.log" | sed 's/^/        /'
o_l=$(grep -c '^run=' "$TMPD/ordered.log")
num "ordered: runs done" "$o_l" eq "$LAEUFE"
num "ordered: writer reached its loop" "$(grep -c '^run=.*started=1' "$TMPD/ordered.log")" eq "$LAEUFE"
num "ordered: runs that reported an fsync before the kill" \
    "$(grep -c '^run=.*synced=[1-9]' "$TMPD/ordered.log")" ge 1
grep '^run=.*fsck=[1-9?]' "$TMPD/ordered.log" | sed 's/^/        /'
num "ordered: fsck errors after replay" "$(grep -c '^run=.*fsck=[1-9]' "$TMPD/ordered.log")" eq 0
num "ordered: second boots without an fsck answer" "$(grep -c '^run=.*fsck=?' "$TMPD/ordered.log")" eq 0
num "ordered: broken data promises" "$(grep -c '^run=.*check=[1-9]' "$TMPD/ordered.log")" eq 0

echo
echo "== 3a2. write order at the device: data flushed before every commit record =="
# 300 MiB in front of the free space are some 150 full bitmap blocks: the first
# allocation scans them all and must not journal them.
head -c 314572800 /dev/urandom > "$TMPD/filler"
bash tools/mkfsfi/mkfs.sh build "$TMPD/full.img" 1048576 --v3 --inodes=1024 \
    --journal --time=1780000000 $SPEC "/tmp/filler=$TMPD/filler" > "$TMPD/mkfull.txt" 2>&1 \
    || bad "mkfs of the filled image"
for r in 1 2; do
    FSR_TX_MAX=100 bash tools/fsrobust/order.sh "$TMPD/full.img" "$TMPD/ordruns" "$r" 2>&1
done > "$TMPD/order.log"
rm -f "$TMPD/filler" "$TMPD/full.img"
sed 's/^/        /' "$TMPD/order.log"
num "order: runs that kept the order and a small transaction" \
    "$(grep -c '^run=.*started=1 check=0' "$TMPD/order.log")" eq 2

echo
echo "== 3b. the plain image (no journal): $LAEUFE kills =="
mkdir -p "$TMPD/plainruns"
export FSR_TOLERATE_LOST=1
seq 201 $((200 + LAEUFE)) | xargs -P "$PAR" -I{} sh -c \
    "bash tools/fsrobust/crash.sh $TMPD/nj.img $TMPD/plainruns {} '' 2>&1" \
    > "$TMPD/plain.log" 2>&1
p_l=$(grep -c '^lauf=' "$TMPD/plain.log")
p_b=$(grep '^lauf=' "$TMPD/plain.log" | grep -vc 'rc2=21')
p_s=$(grep '^lauf=' "$TMPD/plain.log" | grep -c 'schaeden=[1-9]')
p_f=$(grep '^lauf=' "$TMPD/plain.log" | grep -c 'fsck=[1-9]')
p_w=$(grep '^lauf=' "$TMPD/plain.log" | grep -c 'wirt=[1-9]')
p_x=$(grep '^lauf=' "$TMPD/plain.log" | grep -c 'lost=[1-9]')
unset FSR_TOLERATE_LOST
num "plain image: runs done" "$p_l" eq "$LAEUFE"
num "plain image: runs that did not come up again" "$p_b" eq 0
echo "        plain image damage (informational, no journal): guest=$p_s fsck=$p_f host=$p_w of $LAEUFE"
echo "        plain image leaked blocks (deferred free, known and repairable by fsck -r): $p_x of $LAEUFE"

echo "== 4. the control run: the same kills with 'nojournal' =="
echo "        (hier MUESSEN Schaeden auftreten -- sonst misst"
echo "         section 3 nothing)"
seq 101 $((100 + LAEUFE)) | xargs -P "$PAR" -I{} sh -c \
    "bash tools/fsrobust/crash.sh $TMPD/j.img $TMPD/runs {} 'nojournal' 2>&1" \
    > "$TMPD/gegen.log" 2>&1
sort -t= -k2 -n "$TMPD/gegen.log" | grep '^lauf=' | sed 's/^/        /'
g_b=$(grep '^lauf=' "$TMPD/gegen.log" \
      | grep -c 'schaeden=[1-9]\|fsck=[1-9]\|wirt=[1-9]')
if [ "$g_b" -gt 0 ]; then
    ok "without journal damage occurs: $g_b of $LAEUFE runs"
else
    bad "without journal NO damage occurred in $LAEUFE runs -- so"
    echo "        section 3 measures nothing. More runs (FSR_LAEUFE) or"
    echo "        laengere Schreibzeit (FSR_MINMS/FSR_SPANMS) noetig;"
    echo "        gemessen wurden 26 % bei 60 Laeufen."
fi

echo
echo "== 5. a half-written commit is NOT replayed =="
python3 tools/fsrobust/corrupt.py "$TMPD/j.img" "$TMPD/kaputt" jmuell \
    >/dev/null 2>&1 || bad "corrupt.py jmuell"
cp --sparse=always "$TMPD/kaputt/kaputt-jmuell.img" "$TMPD/jm.img"
lauf "$TMPD/jm.img" "script=fsck /dev/hda;exit" "$TMPD/jm.txt" 600
num "der Kern haengt das Abbild trotzdem ein" \
    "$(tr -d '\000' < "$TMPD/jm.txt" | grep -ca 'osum: mount=1')" ge 1
num "die Bestaetigung ist nach dem Einhaengen weg" \
    "$(val "$TMPD/jm.txt" fsck journal_open)" eq 0
num "und das Dateisystem ist unversehrt" \
    "$(val "$TMPD/jm.txt" fsck errors)" eq 0

echo
echo "== 6. /bin/fsck auf mutwillig zerstoerten Abbildern =="
python3 tools/fsrobust/corrupt.py "$TMPD/j.img" "$TMPD/kaputt" \
    > "$TMPD/kaputt.txt" 2>&1 || bad "corrupt.py"
n_k=$(grep -c '^kaputt: ' "$TMPD/kaputt.txt")
num "kaputte Abbilder gebaut" "$n_k" ge 14
fertig=0
haengt=0
for f in "$TMPD"/kaputt/*.img; do
    n=$(basename "$f" .img)
    cp --sparse=always "$f" "$TMPD/fk.img"
    cp --sparse=always "$TMPD/j.img" "$TMPD/fkboot.img"
    timeout 300 $QEMU_X86 -kernel "$TMPD/k.mb" -m 512 \
        -append "osum vfs nokbd script=fsck /dev/hdb;exit" \
        -serial "file:$TMPD/fk.txt" -display none -no-reboot \
        -drive "file=$TMPD/fkboot.img,format=raw,if=ide,index=0" \
        -drive "file=$TMPD/fk.img,format=raw,if=ide,index=1" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    rc=$?
    fe=$(val "$TMPD/fk.txt" fsck errors)
    if [ "$rc" -eq 21 ] && [ -n "$fe" ]; then
        fertig=$((fertig+1))
        printf '        %-22s fehler=%s\n' "$n" "$fe"
    else
        haengt=$((haengt+1))
        printf '        %-22s HAENGT ODER STIRBT (exit %s)\n' "$n" "$rc"
    fi
done
num "kaputte Abbilder, auf denen fsck FERTIG WIRD" "$fertig" eq "$n_k"
num "kaputte Abbilder, auf denen es haengenbleibt" "$haengt" eq 0

echo
echo "        leaked blocks are a known finding, real damage still counts:"
CHK="python3 tools/fsrobust/check.py struktur"
$CHK "$TMPD/kaputt/kaputt-lostblock.img" >/dev/null 2>&1; rc_strict=$?
$CHK "$TMPD/kaputt/kaputt-lostblock.img" --tolerate-lost >/dev/null 2>&1; rc_tol=$?
num "leaked block, strict check" "$rc_strict" eq 1
num "leaked block, tolerant check" "$rc_tol" eq 0
for bad_case in leerkarte doppelt totlink wildzeiger; do
    $CHK "$TMPD/kaputt/kaputt-$bad_case.img" --tolerate-lost >/dev/null 2>&1
    num "counter-proof $bad_case: tolerant check still reports damage" "$?" eq 1
done

cp --sparse=always "$TMPD/kaputt/kaputt-lostblock.img" "$TMPD/rep.img"
cp --sparse=always "$TMPD/j.img" "$TMPD/repboot.img"
fsck2() {
    timeout 300 $QEMU_X86 -kernel "$TMPD/k.mb" -m 512 \
        -append "osum vfs nokbd nowlock script=fsck $1 /dev/hdb;exit" \
        -serial "file:$2" -display none -no-reboot \
        -drive "file=$TMPD/repboot.img,format=raw,if=ide,index=0" \
        -drive "file=$TMPD/rep.img,format=raw,if=ide,index=1" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
}
fsck2 "" "$TMPD/l0.txt"
fsck2 "-r" "$TMPD/l1.txt"
fsck2 "" "$TMPD/l2.txt"
num "leaked block: fsck reports it (lost)" "$(val "$TMPD/l0.txt" fsck lost)" eq 1
num "leaked block: fsck -r repairs it" "$(val "$TMPD/l1.txt" fsck fixed)" eq 1
num "leaked block: clean after repair" "$(val "$TMPD/l2.txt" fsck errors)" eq 0

cp --sparse=always "$TMPD/kaputt/kaputt-leerkarte.img" "$TMPD/rep.img"
cp --sparse=always "$TMPD/j.img" "$TMPD/repboot.img"
fsck2 "" "$TMPD/r0.txt"
v0=$(val "$TMPD/r0.txt" fsck errors)
fsck2 "-r" "$TMPD/r1.txt"
b1=$(val "$TMPD/r1.txt" fsck fixed)
fsck2 "" "$TMPD/r2.txt"
v2=$(val "$TMPD/r2.txt" fsck errors)
num "vor der Reparatur: Fehler" "$v0" gt 0
num "fsck -r hat behoben" "$b1" gt 0
num "nach der Reparatur: Fehler" "$v2" eq 0

echo
echo "== 7. backwards: what worked before still works =="
lauf "$TMPD/nj.img" "script=fsck /dev/hda;exit" "$TMPD/nj.txt" 600
num "eine Platte OHNE Journal haengt sich ein" \
    "$(tr -d '\000' < "$TMPD/nj.txt" | grep -ca 'osum: mount=1')" ge 1
num "und sie meldet 0 Journalbloecke" \
    "$(val "$TMPD/nj.txt" fsck journal)" eq 0
num "und sie ist unversehrt" "$(val "$TMPD/nj.txt" fsck errors)" eq 0
printf 'osum\n' > "$TMPD/sh.elf"
bash tools/mkfsfi/mkfs.sh build "$TMPD/v2a.img" 4096 /bin/ \
    "/bin/sh=$TMPD/sh.elf" >/dev/null 2>&1
bash tools/mkfsfi/mkfs.sh build "$TMPD/v2b.img" 4096 /bin/ \
    "/bin/sh=$TMPD/sh.elf" >/dev/null 2>&1
cmp -s "$TMPD/v2a.img" "$TMPD/v2b.img" \
    && ok "built twice gives the same image octet for octet (version 2)" \
    || bad "two runs of mkfs give different images"
meta_line=$(bash tools/mkfsfi/mkfs.sh meta "$TMPD/v2a.img" 2>/dev/null | head -1) || true
[[ $meta_line == *'version=2 bmblocks=1 isize=128 dirent=32 namelen=24'* ]] \
    && ok "the default is still version 2, unchanged" \
    || bad "the default of mkfs has shifted"

echo
echo "== 8. a bad sector under a checkpoint: read-only, then replayed =="
# Sector 1 is the first allocation bitmap block: every write to it fails.
printf '[inject-error]\nevent = "write_aio"\nerrno = "5"\nsector = "1"\nonce = "off"\n' > "$TMPD/bad.cfg"
cp --sparse=always "$TMPD/j.img" "$TMPD/bad.img"
lauf "blkdebug:$TMPD/bad.cfg:$TMPD/bad.img" \
    "nogroup script=mkdir /tmp/first;mkdir /tmp/second;exit" "$TMPD/bad1.txt" 600
num "the journal aborts on the failed checkpoint" \
    "$(tr -d '\000' < "$TMPD/bad1.txt" | grep -ca 'journal aborted')" eq 1
num "later changes are refused" \
    "$(tr -d '\000' < "$TMPD/bad1.txt" | grep -ca 'cannot create /tmp/second')" ge 1
lauf "$TMPD/bad.img" "script=fsck /dev/hda;exit" "$TMPD/bad2.txt" 600
num "the next mount replays the kept journal" \
    "$(tr -d '\000' < "$TMPD/bad2.txt" | grep -a '^ofsj: nachgetragen=' | tr -dc '0-9')" gt 0
num "and the file system is consistent" "$(val "$TMPD/bad2.txt" fsck errors)" eq 0

echo
echo "== 9. a slow disk is not a broken disk =="
slow=$(bash tools/fsrobust/slowdisk.sh "$TMPD/k.mb" "$TMPD/j.img" "$TMPD")
echo "        $slow"
case "$slow" in
    *"aborted=0 done=1 rc=21") ok "writes stalled for seconds: the change completes and the journal stays alive" ;;
    *) bad "a stalled write broke the file system: $slow" ;;
esac

echo
echo "FSROBUST: $pass bestanden, $fail gescheitert"
[ "$fail" -eq 0 ]
