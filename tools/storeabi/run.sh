#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/storeabi/run.sh -- ABI guard for Store packages (docs/APP-STORE-SPLIT.md), measured on a real
# guest (QEMU/KVM, /bin/opk from this tree, signed sources from the host).
#
#   bash tools/storeabi/run.sh [--keep]
#
# K = kernel app ABI of this tree (kernel/lib/version.fi). PACKAGES (signed, all carry the hallo-1 binary):
#   abiok abi=K   abinew abi=K+1   abinone (no abi field = ABI 1)
#   appv-1 abi=K / appv-2 abi=K+1 (second source)   appw-1 abi=K / appw-2 abi=K (second source)
#
# SECTIONS
#   1. static: publish-bundles stamps abi=, the helper prints K, texts exist in en and de, UI hooks
#   2. build: packages, signed sources, image, install onto an empty disk
#   3. install: abi=K+1 refused (nothing installed), abi=K installed, missing field = ABI 1 installed
#   4. update: appv-2 (abi=K+1) refused, appv-1 stays unchanged; appw-2 (abi=K) is installed
#   5. catalog: the refused update carries the "needs a system update" flag, the accepted one does not
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
KEEP=${1:-}
OUT=${OUT:-$(mktemp -d)}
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

lauf() { # name script [limit]
    OUT="$OUT" bash tools/install/oneshot.sh "$1" platte "$2" "${3:-600}" > /dev/null 2>&1
    sed -i -e 's/\x1b\[[0-9;=]*[a-zA-Z]//g' "$OUT/$1.txt" 2>/dev/null
    cat "$OUT/$1.rc" 2>/dev/null
}

echo "== 1. static =="
K=$(bash tools/store/kernel-abi.sh 2>/dev/null)
case "$K" in ''|*[!0-9]*) bad "tools/store/kernel-abi.sh prints no number ('$K')"; K=1 ;; *) ok "kernel ABI of this tree: $K" ;; esac
N=$((K + 1))
grep -q '^abi=\$ABI$' tools/store/publish-bundles.sh \
    && ok "publish-bundles.sh stamps abi= into the recipe" || bad "publish-bundles.sh has no abi= line"
for l in en de; do
    grep -q '^store.needsys = ' "locale/$l/messages" \
        && ok "locale $l has store.needsys" || bad "locale $l lacks store.needsys"
done
grep -q 's_needsys' kernel/user/store/stlist.fi kernel/user/store/stdview.fi kernel/user/store/stchips.fi \
    && ok "the Store window reads the flag (list, detail, chip)" || bad "Store window ignores the flag"

echo
echo "== 2. build =="
bash tools/install/pakete.sh "$OUT" > "$OUT/pak.log" 2>&1 \
    && ok "base packages + key built" || { cat "$OUT/pak.log"; bad "install/pakete.sh"; }
mkdir -p "$OUT/dsrc" "$OUT/dsrc2" "$OUT/rez"
mkrez() { # dir name version abi(empty = no field)
    {
        echo "name=$2"
        echo "version=$3"
        echo "titel=$2"
        echo "info=abi probe"
        echo "keys=$2,probe"
        echo "handle=konsole"
        [ -n "$4" ] && echo "abi=$4"
        echo "datei=start $OUT/h1.elf"
    } > "$OUT/rez/$2-$3.rezept"
    python3 "$OPK" bauen "$OUT/rez/$2-$3.rezept" -o "$OUT/$1/$2-${3%%.*}.opk"
}
mkrez dsrc abiok 1.0.0 "$K" && mkrez dsrc abinew 1.0.0 "$N" && mkrez dsrc abinone 1.0.0 "" \
    && mkrez dsrc appv 1.0.0 "$K" && mkrez dsrc appw 1.0.0 "$K" \
    && mkrez dsrc2 appv 2.0.0 "$N" && mkrez dsrc2 appw 2.0.0 "$K" \
    && ok "seven probe packages built" || bad "mkrez"
grep -qa "abi=$N" "$OUT/dsrc/abinew-1.opk" && ok "abi= is inside the package metadata (hashed + signed)" \
    || bad "abi= not in package"
for d in dsrc dsrc2; do
    python3 "$OPK" quelle "$OUT/$d" --schluessel "$OUT/geheim.key" > "$OUT/$d.log" 2>&1 \
        && python3 tools/update/signpak.py "$OUT/geheim.key" "$OUT/$d"/*.opk > /dev/null \
        && ok "source /$d signed" || { cat "$OUT/$d.log"; bad "source $d signing"; }
done
EX=""
for d in dsrc dsrc2; do
    EX="$EX /$d/"
    for f in "$OUT/$d"/*; do EX="$EX /$d/$(basename "$f")=$f"; done
done
EXTRA="$EX" bash tools/install/build.sh "$OUT" > "$OUT/build.log" 2>&1 \
    && ok "image built" || { tail -20 "$OUT/build.log"; bad "build.sh"; }
rm -f "$OUT/ziel.img"
head -c $((256 * 1024 * 1024)) /dev/zero > "$OUT/ziel.img"
OUT="$OUT" bash tools/install/oneshot.sh inst iso "install /dev/hda --yes;exit" 900 > /dev/null 2>&1
gleich "install onto empty disk" "$(cat "$OUT/inst.rc" 2>/dev/null)" "21"
cp -f "$OUT/ziel.img" "$OUT/leer.img"

echo
echo "== 3. install =="
lauf i1 "cat /proc/version;opk install /dsrc/abinew-1.opk;opk list;exit" > /dev/null
hat "$OUT/i1.txt" " abi $K" "the guest kernel reports ABI $K in /proc/version"
hat "$OUT/i1.txt" "opk: needs a system update, abi $N (this system: $K): abinew" "abi=$N is refused and names both ABIs"
hatnicht "$OUT/i1.txt" "opk: installed abinew" "and abinew is not installed"
cp -f "$OUT/leer.img" "$OUT/ziel.img"
lauf i2 "opk install /dsrc/abiok-1.opk;opk install /dsrc/abinone-1.opk;opk list;exit" > /dev/null
hat "$OUT/i2.txt" "opk: installed abiok" "abi=$K is installed"
hat "$OUT/i2.txt" "opk: installed abinone" "a package without the abi field counts as ABI 1 and is installed"
hatnicht "$OUT/i2.txt" "needs a system update" "no refusal for either"

echo
echo "== 4. update =="
cp -f "$OUT/leer.img" "$OUT/ziel.img"
lauf u1 "opk install /dsrc/appv-1.opk;opk list;opk update appv --source /dsrc2;opk list;opk install /dsrc/appw-1.opk;opk update appw --source /dsrc2;opk list;exit" > /dev/null
hat "$OUT/u1.txt" "opk: needs a system update, abi $N (this system: $K): appv" "appv-2 (abi=$N) is refused by update"
# list lines only (two leading spaces); "opk: installed appv -> 0" is a generation number, not a hash
seen=$(grep -ao '^  appv -> [0-9a-f]*' "$OUT/u1.txt" | sort -u | wc -l)
gleich "appv keeps one and the same installed package through the refused update" "$seen" "1"
hat "$OUT/u1.txt" "opk: installed appw" "COUNTER-PROOF: appw (abi=$K) installs"
gleich "appw-2 (abi=$K) really replaces appw-1" "$(grep -ac 'opk: installed appw' "$OUT/u1.txt")" "2"

echo
echo "== 5. catalog flag =="
lauf c1 "opk install /dsrc/appv-1.opk;opk install /dsrc/appw-1.opk;opk update appv --source /dsrc2;opk catalog /dsrc2 /kat.txt;cat /kat.txt;exit" > /dev/null
awk -F'\t' '$1=="appv"{print $7}' "$OUT/c1.txt" | tr -d '\r' | grep -qx 1 \
    && ok "catalog: appv carries needs-system-update = 1" || bad "catalog: appv flag missing"
awk -F'\t' '$1=="appw"{print $7}' "$OUT/c1.txt" | tr -d '\r' | grep -qx 0 \
    && ok "catalog: appw (installable update) carries 0" || bad "catalog: appw flag wrong"

echo
echo "=================================================================="
echo "  $pass green, $fail red"
echo "=================================================================="
[ "$fail" = 0 ] || exit 1
exit 0
