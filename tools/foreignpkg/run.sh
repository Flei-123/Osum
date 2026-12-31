#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate: lib/foreignpkg (double-click install of a .deb or AppImage) on the host, good and hostile packages.
# The guest program is built too. FOREIGNPKG_MUTANT=1 removes the set-id check and must turn the gate red.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/firnenv.sh
export FIRNLIB="$ROOT/lib"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok() { echo "  OK    $*"; pass=$((pass+1)); }
bad() { echo "  FAIL  $*"; fail=$((fail+1)); }
command -v mksquashfs >/dev/null 2>&1 || { echo "FOREIGNPKG: skipped, mksquashfs is missing"; exit 0; }

LIB="$ROOT/lib"
if [ "${FOREIGNPKG_MUTANT:-0}" = 1 ]; then
    cp -r lib "$T/lib"; LIB="$T/lib"
    sed -i 's/(mode & SET_ID_BITS) != 0/false/' "$LIB/foreignpkg/judge.fi"
fi
FIRNLIB="$LIB" "$FIRNC" tools/foreignpkg/probe.fi -o "$T/probe" > "$T/b.txt" 2>&1 || { bad "probe build"; head -10 "$T/b.txt"; exit 1; }
"$FIRNC" -c --profile=app -o "$T/g.o" kernel/user/foreigninst.fi > "$T/g.txt" 2>&1 \
    && ld -T kernel/user/user.ld --defsym=USER_ENTRY=_F0.u_start -o "$T/g.elf" "$T/g.o" >> "$T/g.txt" 2>&1 \
    && ok "guest program foreigninst builds and links" || { bad "guest build"; head -10 "$T/g.txt"; }
python3 -I tools/foreignpkg/mkfixtures.py "$T" || { bad "fixtures"; exit 1; }
P="$T/probe"
B="$T/base"; mkdir "$B"

for good in good.deb:demo good.AppImage:good; do
    file=${good%:*}; name=${good#*:}
    "$P" install "$T/$file" good "$B" > "$T/out" && ok "$file installs" || bad "$file: $(tr '\n' ' ' < "$T/out")"
    grep -q "^name=$name$" "$T/out" && grep -q "^bytes=[0-9]*$" "$T/out" && ok "$file: name and size" || bad "$file: $(tr '\n' ' ' < "$T/out")"
    [ -s "$B/$name.osp/origin.meta" ] && ok "$file: origin recorded" || bad "$file: no origin.meta"
    "$P" install "$T/$file" good "$B" > "$T/out"; grep -q "^result=1$" "$T/out" && ok "$file: second install says already there" || bad "$file: reinstall"
done
[ -x "$B/demo.osp/root/usr/bin/demo" ] && [ -x "$B/good.osp/root/AppRun" ] && ok "programs are executable" || bad "programs missing"
grep -q "^origin=Demo <d@example.org>$" "$B/demo.osp/origin.meta" && ok "maintainer is the origin" || bad "origin line"
A="$B/demo.osp"
grep -q "^exec=$A/root/usr/bin/demo --flag$" "$A/lx.app" && grep -q "^check=$A/root/usr/bin/demo$" "$A/lx.app" \
    && grep -q "^needs=runtime-glibc-debian13$" "$A/lx.app" && ok "lx.app names the program and its runtime" || bad "lx.app: $(tr '\n' ' ' < "$A/lx.app")"
grep -q "^name=Demo App$" "$A/INFO" && grep -q "^exec=$A/start$" "$A/INFO" && ok "INFO from the desktop entry" || bad "INFO: $(tr '\n' ' ' < "$A/INFO")"
[ -x "$A/start" ] && [ "$(cat "$A/start")" = "#!/bin/lxapp" ] && ok "start file is the shared launcher" || bad "start file"
grep -q "^exec=$B/good.osp/root/AppRun$" "$B/good.osp/lx.app" && ok "an AppImage starts through AppRun" || bad "AppImage lx.app"
[ ! -e "$T/script-ran" ] && ! find "$B" -name postinst -o -name preinst | grep -q . && ok "maintainer scripts neither run nor unpacked" || bad "maintainer script"

refuse() { # file expected-verdict
    local dir="$T/r-$1"; mkdir "$dir"
    "$P" install "$T/$1" x "$dir" > "$T/out" 2>&1
    grep -q "^verdict=$2$" "$T/out" && grep -q "^result=5$" "$T/out" && ok "$1 refused: $2" || bad "$1: $(tr '\n' ' ' < "$T/out")"
    [ -z "$(ls -A "$dir")" ] && ok "$1: nothing written" || bad "$1: left files"
}
refuse dotdot.deb "unsafe path"
refuse absolute.deb "unsafe path"
refuse chardev.deb "device or special file"
refuse fifo.deb "device or special file"
refuse setuid.deb "setuid or setgid file"
refuse setgid.deb "setuid or setgid file"
refuse linkout.deb "link leaves the package"
refuse linkabs.deb "link leaves the package"
refuse badname.deb "damaged package"
refuse truncated.deb "damaged package"
refuse text.deb "not a .deb or AppImage"
refuse setuid.AppImage "setuid or setgid file"
mkdir "$T/r-noentry"
"$P" install "$T/noentry.deb" x "$T/r-noentry" > "$T/out" 2>&1
grep -q "^result=6$" "$T/out" && [ ! -e "$T/r-noentry/noentry.osp" ] && ok "a package without a program entry is not installed" || bad "noentry: $(tr '\n' ' ' < "$T/out")"
[ ! -e /etc/escape ] && [ ! -e "$T/escape" ] && ok "no file outside the base" || bad "escaped"

echo keep > "$T/outside"; ln -s "$T/outside" "$B/demo.osp/root/usr/planted"
"$P" remove "$B" demo > /dev/null && [ ! -e "$B/demo.osp" ] && ok "uninstall removes the folder" || bad "uninstall"
[ "$(cat "$T/outside")" = keep ] && ok "uninstall does not follow links" || bad "uninstall followed a link"
for name in "../base" ".staging" "" "nothere"; do
    "$P" remove "$B" "$name" > /dev/null 2>&1 && bad "remove '$name' accepted" || ok "remove '$name' refused"
done
[ -d "$B/good.osp" ] && ok "the other package is untouched" || bad "other package gone"

echo "FOREIGNPKG: $pass ok, $fail fail"
[ "$fail" = 0 ]
