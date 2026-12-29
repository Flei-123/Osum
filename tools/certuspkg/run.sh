#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { [ -s "$1" ] && grep -aqF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { [ -s "$1" ] && ! grep -aqF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' present or no output"; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
OPK=${OPK:-$(python3 tools/lib/opkpfad.py)}
PROGS="sh ls cat echo opk apprights"
finish() { echo "CERTUSPKG: $pass passed, $fail failed"; [ "$fail" = 0 ]; exit $?; }

[ "$(grep -x 'version=.*' assets/apps/certus.osp/INFO)" = "$(grep -x 'version=.*' pakete/certus/INFO)" ] && ok "image bundle and package name the same version (no older package offered as update)" || bad "image bundle version differs from the package"
[ ! -e assets/apps/certus.osp/STORE_ONLY ] && ok "bundle ships with the image" || bad "bundle is STORE_ONLY: the image would have no browser"
grep -q 'apps/certus.osp/start' etc/handlers.conf && ! grep -q '/bin/certus' etc/handlers.conf && ok "handlers.conf points at the bundle path" || bad "handlers.conf still names /bin/certus"
grep -E '^ *.* pdfview open certus store ' tools/usbimg/build.sh > /dev/null && ok "base image PROGS holds certus" || bad "base image PROGS has no certus"

. tools/lib/firnenv.sh
mkdir -p "$T/bin" "$T/src"
bash tools/sync/build.sh "$T/bin" 0 $PROGS > "$T/b.txt" 2>&1 && ok "programs build" || { bad "programs build"; head -15 "$T/b.txt"; finish; }
./tools/build-kernel.sh "$T/k0.img" --stufe 0 > "$T/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel build"; finish; }

ELF=${CERTUS:-$(bash tools/certus/ensure.sh)}
[ -s "$ELF" ] || { bad "no Certus ELF"; finish; }
bash tools/certus/package.sh "$T/src/certus-0.86.1.opk" "$ELF" > "$T/pk.txt" 2>&1 && ok "certus-0.86.1.opk builds" || { bad "package builds"; cat "$T/pk.txt"; finish; }
python3 -I tools/pkg/pkg.py show "$T/src/certus-0.86.1.opk" > "$T/show.txt" 2>&1
has "$T/show.txt" "type app" "package type is app"
has "$T/show.txt" "target /apps/certus.osp" "install target is /apps/certus.osp"
python3 "$OPK" schluessel "$T/keys" > /dev/null 2>&1
python3 "$OPK" quelle "$T/src" --schluessel "$T/keys/geheim.key" > /dev/null 2>&1
python3 tools/update/signpak.py "$T/keys/geheim.key" "$T/src/certus-0.86.1.opk" > /dev/null 2>&1

cat > "$T/s.sh" <<'EOS'
echo ==A==
ls /apps
echo ==B==
opk install /t/certus-0.86.1.opk
opk trial ok
opk rebuild
ls /apps
ls -l /apps/certus.osp/start
cat /apps/certus.osp/INFO
echo ==R==
apprights load
apprights get certus
echo ==C==
opk remove certus
opk rebuild
ls /apps
echo ==END==
sleep 3
EOS
bash tools/mkfsfi/mkfs.sh build "$T/g.img" 200000 /bin/ /t/ /system/ /apps/ /store/ /tmp/ /proc/ /dev/ /etc/ /var/ \
    $(for p in $PROGS; do echo "/bin/$p=$T/bin/$p.elf"; done) \
    "/system/schluessel.pub=$T/src/oeffentlich.key" \
    "/t/certus-0.86.1.opk=$T/src/certus-0.86.1.opk" "/t/certus-0.86.1.opk.sig=$T/src/certus-0.86.1.opk.sig" \
    "/t/s.sh=$T/s.sh" > "$T/mkfs.txt" 2>&1 || tail -3 "$T/mkfs.txt"
acc=tcg; [ -e /dev/kvm ] && acc=kvm
timeout 900 qemu-system-x86_64 -accel "$acc" -smp 1 -kernel "$T/k0.img" -m 512 \
    -append "osum vfs nokbd script=sh /t/s.sh;exit" \
    -serial "file:$T/g.txt" -display none -no-reboot \
    -drive "file=$T/g.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
tr -cd '\11\12\15\40-\176' < "$T/g.txt" > "$T/g.klar"
rm -f "$T/g.img"
part() { awk -v a="==$1==" -v b="==$2==" 'index($0,a){f=1;next} index($0,b){f=0} f' "$T/g.klar" > "$T/g.$1"; }
part A B; part B R; part R C; part C END
[ -s "$T/g.A" ] && hasnot "$T/g.A" "certus.osp" "A: the test image starts without a Certus bundle"
has "$T/g.B" "opk: installed certus" "B: the Store package installs"
has "$T/g.B" "certus.osp" "B: /apps/certus.osp is linked"
has "$T/g.B" "$(stat -c%s "$ELF")" "B: start has the exact size of the Certus ELF"
has "$T/g.B" "id=com.fleitec.certus" "B: INFO carries the Certus id"
has "$T/g.B" "net=real" "B: INFO grants the network (a package without it runs offline)"
has "$T/g.R" "net" "R: the installed package gets the network right without a prompt"
hasnot "$T/g.C" "certus.osp" "C: opk remove takes Certus away again"
grep -aiqE 'panic|kernel fault|page fault|exception' "$T/g.klar" && bad "fault on the serial line" || ok "0 faults"
finish
