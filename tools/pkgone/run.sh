#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
PKG="python3 -I tools/pkg/pkg.py"
expect_fail() { if "${@:2}" >"$D/out.txt" 2>&1; then bad "$1"; else ok "$1"; fi; }

$PKG keygen "$D/seed" >"$D/pub.txt" && ok "keygen" || bad "keygen"
$PKG keygen "$D/other" >/dev/null
mkdir -p "$D/feed"

$PKG convert bundle assets/apps/nedit.osp --feed "$D/feed" --seed "$D/seed" >/dev/null && ok "convert bundle -> app package" || bad "convert bundle"
$PKG show "$D/feed/nedit-1.0.0.opk" > "$D/show.txt" 2>&1
grep -q '^type app' "$D/show.txt" && grep -q '^target /apps/nedit.osp' "$D/show.txt" && ok "app: type and install target" || bad "app: type and install target"

printf 'OSUMMOD-dummy' > "$D/dummy.omod"
python3 -I tools/drvstore/mkpkg.py build "$D/drv" --name edudemo --rank 10 --module "$D/dummy.omod" --match "pci 1234:11e8" >/dev/null
$PKG convert driver "$D/drv/edudemo" --feed "$D/feed" --seed "$D/seed" >/dev/null && ok "convert driver dir -> driver package" || bad "convert driver"
$PKG show "$D/feed/edudemo-"*.opk > "$D/show.txt" 2>&1
grep -q '^type driver' "$D/show.txt" && grep -q '^target /lib/drivers/edudemo' "$D/show.txt" && ok "driver: type and install target" || bad "driver: type and install target"
grep -q '^file driver.inf.sig' "$D/show.txt" && ok "driver: signature file travels in the payload" || bad "driver: signature file missing"

mkdir -p "$D/stand"
printf 'kernel-bytes' > "$D/stand/kernel-1.mb"; printf 'prog-bytes' > "$D/stand/f1-explorer"
K=$(sha256sum "$D/stand/kernel-1.mb" | cut -c1-64); F=$(sha256sum "$D/stand/f1-explorer" | cut -c1-64)
printf 'OTA3\nrevision\t1\nsysfile\tkernel\t%s\t12\tkernel-1.mb\nsysfile\tfile\t%s\t10\tf1-explorer\texplorer\n' "$K" "$F" > "$D/stand/LISTING"
$PKG convert system "$D/stand" --feed "$D/feed" --seed "$D/seed" --abi 1 --version 1 >/dev/null && ok "convert system feed stand -> system package" || bad "convert system"
$PKG show "$D/feed/system-base-1.opk" > "$D/show.txt" 2>&1
grep -q '^file boot/osum.mb' "$D/show.txt" && grep -q '^file bin/explorer' "$D/show.txt" && ok "system: kernel and programs in one package" || bad "system: files"

$PKG index "$D/feed" --seed "$D/seed" >"$D/n.txt" && [ "$(cat "$D/n.txt")" = 3 ] && ok "index lists 3 packages" || bad "index"
$PKG verify "$D/feed" --seed "$D/seed" >/dev/null && ok "feed verifies" || bad "feed verify"
cut -f7 "$D/feed/INDEX" | sort | tr '\n' ' ' | grep -q 'app driver system' && ok "index carries the type column" || bad "index type column"

cp -r "$D/feed" "$D/f2"; printf 'X' | dd of="$D/f2/nedit-1.0.0.opk" bs=1 seek=100 conv=notrunc 2>/dev/null
expect_fail "counter-proof: flipped payload byte refused" $PKG verify "$D/f2" --seed "$D/seed"
cp -r "$D/feed" "$D/f3"; head -c 64 /dev/urandom > "$D/f3/nedit-1.0.0.opk.sig"
expect_fail "counter-proof: wrong package signature refused" $PKG verify "$D/f3" --seed "$D/seed"
cp -r "$D/feed" "$D/f4"; printf 'x\n' >> "$D/f4/INDEX"
expect_fail "counter-proof: tampered index refused" $PKG verify "$D/f4" --seed "$D/seed"
expect_fail "counter-proof: other key refused" $PKG verify "$D/feed" --seed "$D/other"

mkdir -p "$D/bad"
python3 -I - "$D" <<'PY'
import sys
sys.path.insert(0, "tools/pkg")
import feed, manifest, opkfile, keys
d = sys.argv[1]
seed = keys.read_seed(d + "/seed")
cases = {
    "unknown type": ({"name": "x", "version": "1", "type": "bogus"}, [("a", 102, 0o644, b"1")]),
    "driver without inf": ({"name": "x", "version": "1", "type": "driver", "module": "m.omod"}, [("m.omod", 102, 0o644, b"1")]),
    "system without abi": ({"name": "x", "version": "1", "type": "system"}, [("bin/a", 102, 0o755, b"1")]),
    "system outside bin": ({"name": "x", "version": "1", "type": "system", "abi": "1"}, [("lib/a", 102, 0o755, b"1")]),
    "reserved name": ({"name": "kernel", "version": "1"}, [("a", 102, 0o644, b"1")]),
    "no version": ({"name": "x"}, [("a", 102, 0o644, b"1")]),
}
failed = 0
for label, (meta, entries) in cases.items():
    try:
        feed.write_package(d + "/bad", meta, entries, seed)
        print("FAIL accepted: " + label)
        failed += 1
    except feed.FeedError:
        print("OK refused: " + label)
try:
    opkfile.unpack(b"OSP-OLD" + bytes(80))
    print("FAIL old format accepted")
    failed += 1
except opkfile.OpkError:
    print("OK refused: old format")
sys.exit(failed)
PY
rc=$?
[ "$rc" = 0 ] && ok "manifest rules: 7 refusals" || bad "manifest rules ($rc refusals missing)"
bash tools/pkgone/publish.sh > "$D/publish.txt" 2>&1 && ok "publish tool: dry run, additive, backup, rollback" || { bad "publish tool"; tail -8 "$D/publish.txt"; }
echo "PKGONE: $pass passed, $fail failed"
[ "$fail" = 0 ]
