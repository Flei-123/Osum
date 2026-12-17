#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate: lib/unpack (ar/.deb and squashfs readers on top of the Firn compress libs) against the real
# tools as oracle: dpkg-deb, unsquashfs, mksquashfs. Host programs; the guest ELF is built too.
#   UNPACK_REAL_DEB=<file.deb> adds a real Debian package (xz data tar).
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
. tools/lib/firnenv.sh
export FIRNLIB="$ROOT/lib"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok() { echo "  OK    $*"; pass=$((pass+1)); }
bad() { echo "  FAIL  $*"; fail=$((fail+1)); }
MK="python3 -I tools/unpack/mkfixtures.py"
for tool in dpkg-deb mksquashfs unsquashfs xz zstd gzip; do
    command -v "$tool" >/dev/null 2>&1 || { echo "UNPACK: skipped, $tool is missing"; exit 0; }
done

# one line per node: path, type, perm (not for dirs: safefs adds u+rwx), size or link target, sha256 of files
tree_sig() {
    (cd "$1" && find . -mindepth 1 | LC_ALL=C sort | while read -r p; do
        if [ -L "$p" ]; then echo "$p l $(readlink "$p")"
        elif [ -d "$p" ]; then echo "$p d"
        else echo "$p f $(stat -c %a "$p") $(stat -c %s "$p") $(sha256sum < "$p" | cut -c1-16)"; fi
    done)
}
same_tree() { # label dirA dirB
    tree_sig "$2" > "$T/sigA"; tree_sig "$3" > "$T/sigB"
    if [ -s "$T/sigA" ] && cmp -s "$T/sigA" "$T/sigB"; then ok "$1: $(wc -l < "$T/sigA") nodes identical to the oracle"; else bad "$1: tree differs from the oracle"; diff "$T/sigA" "$T/sigB" | head -6; fi
}
refuses() { # label expected-empty-dir command...
    local label=$1 dir=$2; shift 2
    if "$@" > "$T/out" 2> "$T/err"; then bad "$label: accepted"; else ok "$label: refused (rc=$?)"; fi
    [ -z "$(ls -A "$dir" 2>/dev/null)" ] && ok "$label: nothing written" || bad "$label: left files in $dir"
}

echo "== 1. build =="
"$FIRNC" tools/unpack/probe.fi -o "$T/probe" > "$T/b.txt" 2>&1 && ok "probe builds (host)" || { bad "probe build"; head -10 "$T/b.txt"; echo "UNPACK: $pass ok, $fail fail"; exit 1; }
"$FIRNC" -c --profile=app -o "$T/p.o" tools/unpack/probe.fi > "$T/g.txt" 2>&1 && ld -T kernel/user/user.ld -o "$T/probe.elf" "$T/p.o" > "$T/g2.txt" 2>&1 \
    && ok "probe builds for the OrientOS guest (profile app)" || { bad "guest build"; head -10 "$T/g.txt" "$T/g2.txt"; }
P="$T/probe"
$MK tree "$T/src"

echo "== 2. .deb: ar + control + data tar (xz, zstd, gzip, none) =="
mkdir -p "$T/deb/DEBIAN"; cp -a "$T/src/." "$T/deb/"
printf 'Package: demo\nVersion: 1.2-3\nArchitecture: amd64\nMaintainer: t <t@example.org>\nDepends: libc6 (>= 2.34),\n libx (>= 1)\nDescription: demo package\n second line of the text\n' > "$T/deb/DEBIAN/control"
for z in xz zstd gzip none; do
    dpkg-deb -Z"$z" -b "$T/deb" "$T/demo-$z.deb" > /dev/null 2>&1 || { bad "dpkg-deb -Z$z"; continue; }
    D="$T/demo-$z.deb"
    [ "$($P deb-members "$D" | tr '\n' ' ')" = "$(ar t "$D" | tr '\n' ' ')" ] && ok "$z: member names equal ar t" || bad "$z: member names"
    [ "$($P deb-field "$D" Version)" = "$(dpkg-deb -f "$D" Version)" ] && ok "$z: Version field" || bad "$z: Version field"
    [ "$($P deb-field "$D" Depends | tr -d '\n')" = "$(dpkg-deb -f "$D" Depends)" ] && ok "$z: folded Depends field (line breaks dropped)" || bad "$z: Depends field"
    [ -z "$($P deb-field "$D" NoSuchField)" ] && ok "$z: absent field is empty" || bad "$z: absent field"
    mkdir "$T/x-$z" "$T/o-$z"
    $P deb-extract "$D" "$T/x-$z" > /dev/null 2>&1; dpkg-deb -x "$D" "$T/o-$z"
    same_tree "$z: extraction" "$T/x-$z" "$T/o-$z"
done
if [ -n "${UNPACK_REAL_DEB:-}" ] && [ -f "$UNPACK_REAL_DEB" ]; then
    mkdir "$T/rx" "$T/ro"; $P deb-extract "$UNPACK_REAL_DEB" "$T/rx" > /dev/null 2>&1; dpkg-deb -x "$UNPACK_REAL_DEB" "$T/ro"
    same_tree "real deb $(basename "$UNPACK_REAL_DEB")" "$T/rx" "$T/ro"
    [ "$($P deb-field "$UNPACK_REAL_DEB" Depends)" = "$(dpkg-deb -f "$UNPACK_REAL_DEB" Depends)" ] && ok "real deb: Depends field" || bad "real deb: Depends field"
else
    echo "  SKIP  UNPACK_REAL_DEB not set"
fi

echo "== 3. .deb mutants =="
SIZE=$(stat -c %s "$T/demo-xz.deb")
$MK flip "$T/demo-xz.deb" "$T/m1.deb" $((SIZE - 100)); mkdir "$T/mx1"
refuses "flipped byte in the xz data tar (CRC)" "$T/mx1" $P deb-extract "$T/m1.deb" "$T/mx1"
$MK cut "$T/demo-xz.deb" "$T/m2.deb" 60; mkdir "$T/mx2"
refuses "truncated deb" "$T/mx2" $P deb-extract "$T/m2.deb" "$T/mx2"
$MK poke "$T/demo-xz.deb" "$T/m3.deb" 0 3c3c3c3c; mkdir "$T/mx3"
refuses "broken ar magic" "$T/mx3" $P deb-extract "$T/m3.deb" "$T/mx3"
# std.safefs refuses absolute symlink targets (a deb with /usr/... links needs a converter that rewrites them)
mkdir -p "$T/abs/DEBIAN" "$T/abs/etc"; cp "$T/deb/DEBIAN/control" "$T/abs/DEBIAN/"; ln -s /usr/share/x "$T/abs/etc/abs-link"
dpkg-deb -Znone -b "$T/abs" "$T/abs.deb" > /dev/null 2>&1; mkdir "$T/mx5"
refuses "absolute symlink target (safefs policy)" "$T/mx5" $P deb-extract "$T/abs.deb" "$T/mx5"
$MK evildeb "$T/evil.deb"; mkdir "$T/mx4" "$T/mx4/in"; rmdir "$T/mx4/in"
refuses "data tar with ../ and absolute names" "$T/mx4" $P deb-extract "$T/evil.deb" "$T/mx4"
[ ! -e "$T/evil" ] && [ ! -e /abs-evil ] && ok "nothing escaped the target directory" || bad "an evil file was written outside"

echo "== 4. squashfs: gzip, xz, zstd; behind a junk prefix =="
for c in gzip xz zstd; do
    mksquashfs "$T/src" "$T/$c.sq" -comp "$c" -b 65536 -noappend -no-xattrs -quiet > /dev/null 2>&1 || { bad "mksquashfs $c"; continue; }
    unsquashfs -n -d "$T/uo-$c" "$T/$c.sq" > /dev/null 2>&1
    mkdir "$T/ux-$c"; $P sq-extract "$T/$c.sq" 0 "$T/ux-$c" > /dev/null 2>&1
    same_tree "$c: extraction" "$T/ux-$c" "$T/uo-$c"
    $P sq-cat "$T/$c.sq" 0 usr/bin/big | cmp -s - "$T/src/usr/bin/big" && ok "$c: multi-block file content" || bad "$c: usr/bin/big content"
    $P sq-cat "$T/$c.sq" 0 usr/share/sparse.bin | cmp -s - "$T/src/usr/share/sparse.bin" && ok "$c: file with compressed zero runs" || bad "$c: sparse content"
    $P sq-cat "$T/$c.sq" 0 usr/share/x/f5.txt | cmp -s - "$T/src/usr/share/x/f5.txt" && ok "$c: fragment tail file" || bad "$c: fragment file"
    [ "$($P sq-list "$T/$c.sq" 0 | grep -c .)" = "$(unsquashfs -n -l "$T/$c.sq" | grep -c '^squashfs-root/')" ] && ok "$c: entry count equals unsquashfs" || bad "$c: entry count"
    $P sq-list "$T/$c.sq" 0 | grep -q '^link .* usr/share/x/link -> ../bin/big$' && ok "$c: relative symlink target" || bad "$c: symlink target"
done
$MK prefix "$T/xz.sq" "$T/off.sq" 4096
mkdir "$T/uxo"; $P sq-extract "$T/off.sq" 4096 "$T/uxo" > /dev/null 2>&1
same_tree "xz image at offset 4096 (AppImage style)" "$T/uxo" "$T/uo-xz"

echo "== 5. squashfs mutants =="
SQ=$(stat -c %s "$T/gzip.sq")
$MK cut "$T/xz.sq" "$T/s1.sq" 60; mkdir "$T/sx1"
refuses "truncated image" "$T/sx1" $P sq-extract "$T/s1.sq" 0 "$T/sx1"
$MK poke "$T/xz.sq" "$T/s2.sq" 0 00000000; mkdir "$T/sx2"
refuses "broken magic" "$T/sx2" $P sq-extract "$T/s2.sq" 0 "$T/sx2"
$MK poke "$T/xz.sq" "$T/s3.sq" 20 0300; mkdir "$T/sx3"
refuses "compressor id lzo (unsupported)" "$T/sx3" $P sq-extract "$T/s3.sq" 0 "$T/sx3"
$MK poke "$T/xz.sq" "$T/s4.sq" 28 0300; mkdir "$T/sx4"
refuses "squashfs version 3" "$T/sx4" $P sq-extract "$T/s4.sq" 0 "$T/sx4"
for c in gzip xz; do
    $MK flip "$T/$c.sq" "$T/s5.sq" 300150
    $P sq-cat "$T/s5.sq" 0 usr/share/sparse.bin > /dev/null 2>&1 && bad "$c: flipped byte in a compressed block was accepted" || ok "$c: flipped byte in a compressed block is caught by the checksum"
done
mkdir -p "$T/esc/a"; ln -s ../../outside "$T/esc/a/up"; mksquashfs "$T/esc" "$T/esc.sq" -noappend -quiet > /dev/null 2>&1; mkdir "$T/sx6"
refuses "symlink that climbs out of the target" "$T/sx6" $P sq-extract "$T/esc.sq" 0 "$T/sx6"

echo "UNPACK: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
