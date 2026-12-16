#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
KEEP=${1:-}
OUT=${OUT:-$(mktemp -d /tmp/pkgone-run.XXXXXX)}
export OUT
[ "$KEEP" = "--keep" ] || trap 'rm -rf "$OUT"' EXIT
OPK=${OPK:-$(python3 tools/lib/opkpfad.py)}
export OPK

pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
gleich() { if [ "$2" = "$3" ]; then ok "$1: $2"; else bad "$1: '$2', expected '$3'"; fi; }
hat() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hatnicht() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' present but must not be" || ok "$3"; }

lauf() {
    OUT="$OUT" bash tools/install/oneshot.sh "$1" platte "$2" "${3:-600}" \
        > /dev/null 2>&1
    sed -i -e 's/\x1b\[[0-9;=]*[a-zA-Z]//g' "$OUT/$1.txt" 2>/dev/null
    cat "$OUT/$1.rc" 2>/dev/null
}
echo "== 1. build =="
bash tools/install/pakete.sh "$OUT" > "$OUT/pak.log" 2>&1 \
    && ok "base packages + key built" || { cat "$OUT/pak.log"; bad "install/pakete.sh"; }
mkdir -p "$OUT/dsrc" "$OUT/rez"
rm -f "$OUT/dsrc"/*
mkrez() {
    {
        echo "name=$1"
        echo "version=1.0.0"
        echo "titel=$1"
        echo "info=type probe"
        echo "keys=$1,probe"
        echo "handle=konsole"
        [ -n "$2" ] && echo "type=$2"
        echo "datei=start $OUT/h1.elf"
    } > "$OUT/rez/$1.rezept"
    python3 "$OPK" bauen "$OUT/rez/$1.rezept" -o "$OUT/dsrc/$1-1.opk"
}
printf 'name=guestdrv\nversion=1.0.0\ntype=driver\ndatei=start h1.elf\n' > "$OUT/rez/guestdrv.rezept"
cp "$OUT/h1.elf" "$OUT/rez/h1.elf"
mkrez typeplain "" && mkrez typeapp app && mkrez typedrv driver && mkrez typesys system \
    && mkrez typebogus bogus && ok "five typed packages built" || bad "mkrez"
bash tools/module/build.sh "$OUT/edudemo.omod" --source module/store/edudemo.fi > "$OUT/mod.log" 2>&1 \
    && ok "driver module built and signed" || { tail -5 "$OUT/mod.log"; bad "module build"; }
mkdir -p "$OUT/drvfeed"
head -c 32 /dev/urandom > "$OUT/throwaway.seed"
for d in edudemo edudemo2; do
    python3 tools/drvstore/mkpkg.py build "$OUT/drvsrc" --module "$OUT/edudemo.omod" --name "$d" --match "pci 1234:11e8" --rights mmio > /dev/null
    python3 tools/pkg/pkg.py convert driver "$OUT/drvsrc/$d" --feed "$OUT/drvfeed" --seed "$OUT/throwaway.seed" --version 1 > /dev/null
done
cp "$OUT/drvfeed"/edudemo-*.opk "$OUT/drvfeed"/edudemo2-*.opk "$OUT/dsrc/" 2>/dev/null \
    && ok "two real driver packages converted" || bad "driver package conversion"
DRV1=$(basename "$(ls "$OUT"/dsrc/edudemo-*.opk | head -1)")
DRV2=$(basename "$(ls "$OUT"/dsrc/edudemo2-*.opk | head -1)")
python3 "$OPK" quelle "$OUT/dsrc" --schluessel "$OUT/geheim.key" > "$OUT/dsrc.log" 2>&1 \
    && python3 tools/update/signpak.py "$OUT/geheim.key" "$OUT/dsrc"/*.opk > /dev/null \
    && ok "source /dsrc signed" || { cat "$OUT/dsrc.log"; bad "source signing"; }
grep -qa "type=driver" "$OUT/dsrc/typedrv-1.opk" && ok "type= is inside the package metadata (hashed + signed)" \
    || bad "type= not in package"

EX="/dsrc/ /rez/"
for f in "$OUT/dsrc"/*; do EX="$EX /dsrc/$(basename "$f")=$f"; done
for f in typebogus guestdrv; do EX="$EX /rez/$f.rezept=$OUT/rez/$f.rezept"; done
EX="$EX /rez/h1.elf=$OUT/rez/h1.elf"
PROGS="$(sed -n 's/^PROGS=${PROGS:-"\(.*\)"}$/\1/p' tools/install/build.sh) drvctl" EXTRA="$EX" bash tools/install/build.sh "$OUT" > "$OUT/build.log" 2>&1 \
    && ok "image built" || { tail -20 "$OUT/build.log"; bad "build.sh"; }
rm -f "$OUT/ziel.img"
head -c $((256 * 1024 * 1024)) /dev/zero > "$OUT/ziel.img"
OUT="$OUT" bash tools/install/oneshot.sh inst iso "install /dev/hda --yes;exit" 900 > /dev/null 2>&1
gleich "install onto empty disk" "$(cat "$OUT/inst.rc" 2>/dev/null)" "21"
cp -f "$OUT/ziel.img" "$OUT/leer.img"

echo
echo "== 2. install by type =="
rc=$(lauf t1 "opk install /dsrc/typeplain-1.opk;opk install /dsrc/typeapp-1.opk;opk list;exit")
hat "$OUT/t1.txt" "opk: installed typeplain" "package without a type installs as an app"
hat "$OUT/t1.txt" "opk: installed typeapp" "type=app installs"
cp -f "$OUT/leer.img" "$OUT/ziel.img"
rc=$(lauf t2 "opk install /dsrc/typedrv-1.opk;opk install /dsrc/typesys-1.opk;opk install /dsrc/typebogus-1.opk;opk list;exit")
hat "$OUT/t2.txt" "opk: this system cannot install that package type yet" "system type is refused until routed"
hat "$OUT/t2.txt" "opk: driver package refused by drvpkg" "a type=driver package without driver.inf is refused"
hat "$OUT/t2.txt" "opk: unknown package type" "an unknown type is refused"
hatnicht "$OUT/t2.txt" "opk: installed driver typedrv" "broken driver package not installed"
hatnicht "$OUT/t2.txt" "opk: installed typesys" "system package not installed"
hatnicht "$OUT/t2.txt" "opk: installed typebogus" "bogus package not installed"

echo
echo "== 2b. driver routing =="
cp -f "$OUT/leer.img" "$OUT/ziel.img"
rc=$(lauf d1 "opk install /dsrc/$DRV1;ls /lib/drivers/edudemo;drvctl install /dsrc/$DRV2;ls /lib/drivers/edudemo2;ls /lib/drivers/edudemo2/driver.inf.sig;exit")
hat "$OUT/d1.txt" "opk: installed driver edudemo (active after reboot)" "opk install routes type=driver to /lib/drivers"
hat "$OUT/d1.txt" "./ ../ edudemo.omod" "module landed in /lib/drivers/edudemo"
hat "$OUT/d1.txt" "driver.inf.sig driver.inf" "manifest + signature landed in /lib/drivers/edudemo"
hat "$OUT/d1.txt" "opk: installed driver edudemo2" "drvctl install accepts an .opk"
hat "$OUT/d1.txt" "/lib/drivers/edudemo2/driver.inf.sig" "signature file copied for the kernel scan"
hatnicht "$OUT/d1.txt" "refused by drvpkg" "no driver refusal in the good run"

echo
echo "== 3. show and build =="
rc=$(lauf s1 "opk show /dsrc/typedrv-1.opk;opk build /rez/typebogus.rezept -o /rez/bogusout.opk;opk build /rez/guestdrv.rezept -o /rez/knownout.opk;ls /rez/knownout.opk;ls /rez/bogusout.opk;exit")
hat "$OUT/s1.txt" "type driver" "show prints the type"
hat "$OUT/s1.txt" "opk: unknown package type in the recipe: bogus" "guest build refuses an unknown type"
tr -d '\r' < "$OUT/s1.txt" > "$OUT/s1.clean"
grep -qaE "^/rez/knownout.opk *$" "$OUT/s1.clean" && ok "guest build accepts a known type" || bad "guest build accepts a known type"
grep -qaE "^/rez/bogusout.opk *$" "$OUT/s1.clean" && bad "refused build leaves no file" || ok "refused build leaves no file"

echo
echo "=================================================================="
echo "  $pass green, $fail red"
echo "=================================================================="
[ "$fail" = 0 ] || exit 1
exit 0
