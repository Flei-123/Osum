#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/pkgremove/run.sh -- preinstalled packages (jarvisd, xremote) can be removed and reinstalled.
#
#   /root/jarvis/bin/heavy bash tools/pkgremove/run.sh
#
# One disk image, five boots of the same file (so the removal has to survive a restart):
#   1  preinstalled: jarvisd and xremote run, xremote has its Settings page
#   2  `opk remove jarvisd` + `opk remove xremote`
#   3  restart: neither runs, no autostart entry, no Settings page, no files left
#   4  `opk install` both again
#   5  restart: both run again, Settings page back
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
. tools/lib/firnenv.sh
firnenv_need_firnc1
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -aqF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { ! grep -aqF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' present"; }
state() { grep -aE "^$2 (running|stopped|done|waiting|failed) " "$1" | tail -1 | awk '{print $2}'; }
finish() { echo "PKGREMOVE: $pass passed, $fail failed"; [ "$fail" = 0 ]; exit $?; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
OPK=${OPK:-$(python3 tools/lib/opkpfad.py)}
. tools/usbimg/presets.sh
PROGS="init svc sh ls cat echo sleep opk $(preset_payload_progs jarvisd)"

mkdir -p "$T/bin" "$T/opk" "$T/keys"
bash tools/sync/build.sh "$T/bin" 0 $PROGS > "$T/b.txt" 2>&1 && ok "programs build" || { bad "programs build"; tail -8 "$T/b.txt"; finish; }
"$FIRNC" --profile=app -c kernel/app/jarvisd.fi -o "$T/jarvisd.o" > "$T/jd.txt" 2>&1 \
    && ld -T kernel/user/user.ld -o "$T/bin/jarvisd.elf" "$T/jarvisd.o" 2>> "$T/jd.txt" && ok "jarvisd builds" || { bad "jarvisd build"; tail -5 "$T/jd.txt"; finish; }
bash tools/build-kernel.sh "$T/k0.img" --stufe 0 > "$T/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel build"; finish; }

OPK_KEEP_DIR="$T/opk" bash tools/usbimg/preinstall.sh "$T/root" "$T/bin" jarvisd xremote > "$T/pre.txt" 2>&1 \
    && ok "packages preinstall into a staging root" || { bad "preinstall"; tail -8 "$T/pre.txt"; finish; }
python3 "$OPK" schluessel "$T/keys" > /dev/null 2>&1
python3 "$OPK" quelle "$T/opk" --schluessel "$T/keys/geheim.key" > /dev/null 2>&1
for pkg in "$T"/opk/*.opk; do python3 tools/update/signpak.py "$T/keys/geheim.key" "$pkg" > /dev/null 2>&1; done

printf 'sh:*:ctrl:/bin/sh\n' > "$T/inittab"
printf 'grafik\n' > "$T/ziel"
cat > "$T/probe.sh" <<'EOS'
sleep 6
svc status
echo ==APPS==
ls /apps
echo ==STORE==
ls /store
echo ==SETTINGS==
cat /apps/xremote.osp/SETTINGS
echo ==END==
EOS
printf 'opk remove jarvisd\nopk remove xremote\nopk rebuild\necho ==END==\n' > "$T/remove.sh"
printf 'opk install /t/jarvisd.opk\nopk install /t/xremote.opk\nopk rebuild\necho ==END==\n' > "$T/install.sh"

IMG="$T/disk.img"
dirs="/bin/ /etc/ /run/ /var/ /var/log/ /t/ /tmp/ /apps/ /store/ /system/"
spec=""; for p in init svc sh ls cat echo sleep opk; do spec="$spec /bin/$p=$T/bin/$p.elf@755:0:0"; done
bash tools/mkfsfi/mkfs.sh build "$IMG" 60000 $dirs $spec \
    "/etc/inittab=$T/inittab@644:0:0" "/etc/ziel=$T/ziel@644:0:0" "/system/schluessel.pub=$T/opk/oeffentlich.key" \
    "/t/probe.sh=$T/probe.sh@644:0:0" "/t/remove.sh=$T/remove.sh@644:0:0" "/t/install.sh=$T/install.sh@644:0:0" \
    "/t/jarvisd.opk=$T/opk/jarvisd.opk" "/t/jarvisd.opk.sig=$T/opk/jarvisd.opk.sig" \
    "/t/xremote.opk=$T/opk/xremote.opk" "/t/xremote.opk.sig=$T/opk/xremote.opk.sig" \
    $(python3 tools/xremote/mkfsargs.py "$T/root") > "$T/mkfs.txt" 2>&1 && ok "disk image" || { bad "disk image"; tail -5 "$T/mkfs.txt"; finish; }

ACCEL=tcg; [ -e /dev/kvm ] && ACCEL=kvm
boot() {
    timeout 300 qemu-system-x86_64 -accel "$ACCEL" -smp 1 -kernel "$T/k0.img" -m 512 \
        -append "osum vfs nokbd noproc nofs noring3 script=sh $2" \
        -serial "file:$T/$1.raw" -display none -no-reboot \
        -drive "file=$IMG,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
    tr -cd '\11\12\15\40-\176' < "$T/$1.raw" > "$T/$1.txt"
}
part() { awk -v a="==$2==" -v b="==$3==" 'index($0,a){f=1;next} index($0,b){f=0} f' "$1"; }
runs() { case "$(state "$1" "$2")" in running|waiting) true ;; *) false ;; esac && ok "$3" || bad "$3 (state '$(state "$1" "$2")')"; }

echo "== 1. preinstalled =="
boot b1 /t/probe.sh
runs "$T/b1.txt" jarvisd "jarvisd runs"
runs "$T/b1.txt" xremote "xremote runs"
part "$T/b1.txt" APPS STORE | grep -q jarvisd.osp && ok "/apps lists jarvisd.osp" || bad "/apps lists jarvisd.osp"
part "$T/b1.txt" SETTINGS END | grep -q "manifest 1" && ok "xremote Settings page manifest present" || bad "xremote Settings page missing"

echo "== 2. remove =="
boot b2 /t/remove.sh
has "$T/b2.txt" "opk: removed jarvisd" "opk removes jarvisd"
has "$T/b2.txt" "opk: removed xremote" "opk removes xremote"

echo "== 3. restart after removal =="
boot b3 /t/probe.sh
[ -z "$(state "$T/b3.txt" jarvisd)" ] && ok "jarvisd is not started, no autostart entry left" || bad "jarvisd still in svc status"
[ -z "$(state "$T/b3.txt" xremote)" ] && ok "xremote is not started, no autostart entry left" || bad "xremote still in svc status"
part "$T/b3.txt" APPS SETTINGS > "$T/b3.dirs"
hasnot "$T/b3.dirs" "jarvisd" "no jarvisd in /apps or /store"
hasnot "$T/b3.dirs" "xremote" "no xremote in /apps or /store"
part "$T/b3.txt" SETTINGS END | grep -q "manifest 1" && bad "xremote Settings page still there" || ok "xremote Settings page is gone"

echo "== 4. reinstall =="
boot b4 /t/install.sh
has "$T/b4.txt" "opk: installed jarvisd" "opk installs jarvisd"
has "$T/b4.txt" "opk: installed xremote" "opk installs xremote"

echo "== 5. restart after reinstall =="
boot b5 /t/probe.sh
runs "$T/b5.txt" jarvisd "jarvisd runs again"
runs "$T/b5.txt" xremote "xremote runs again"
part "$T/b5.txt" SETTINGS END | grep -q "manifest 1" && ok "xremote Settings page is back" || bad "xremote Settings page missing"
grep -aiqE 'panic|kernel fault|page fault' "$T"/b?.txt && bad "fault on the serial line" || ok "0 faults"
finish
