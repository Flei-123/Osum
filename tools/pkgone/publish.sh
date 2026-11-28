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

$PKG keygen "$D/seed" >/dev/null
mkdir -p "$D/src1" "$D/src2" "$D/root"
$PKG convert bundle assets/apps/nedit.osp --feed "$D/src1" --seed "$D/seed" >/dev/null
printf 'OSUMMOD-dummy' > "$D/dummy.omod"
python3 -I tools/drvstore/mkpkg.py build "$D/drv" --name edudemo --rank 10 --module "$D/dummy.omod" --match "pci 1234:11e8" >/dev/null
$PKG convert driver "$D/drv/edudemo" --feed "$D/src2" --seed "$D/seed" >/dev/null

PUB="$PKG publish"
$PUB "$D/src1" --channel dev --root "$D/root" --seed "$D/seed" > "$D/dry.txt" 2>&1
grep -q "would publish nedit" "$D/dry.txt" && [ ! -e "$D/root/dev" ] && ok "dry run is the default and writes nothing" || bad "dry run"
$PUB "$D/src1" --channel dev --root "$D/root" --seed "$D/seed" --apply > "$D/a1.txt" 2>&1 && ok "apply publishes into the channel" || bad "apply"
$PKG verify "$D/root/dev" --seed "$D/seed" > /dev/null && ok "published channel verifies" || bad "channel verify"
cp "$D/root/dev/INDEX" "$D/index1"
$PUB "$D/src2" --channel dev --root "$D/root" --seed "$D/seed" --apply > "$D/a2.txt" 2>&1 && ok "second publish is additive" || bad "second publish"
[ "$(wc -l < "$D/root/dev/INDEX")" = 2 ] && [ -f "$D/root/dev/nedit-1.0.0.opk" ] && ok "old package kept, index lists both" || bad "additive index"
grep -q '^backup ' "$D/a2.txt" && ok "backup taken before writing" || bad "backup line"
$PUB "$D/src2" --channel stable --root "$D/root" --seed "$D/seed" --apply >/dev/null && [ -f "$D/root/stable/INDEX" ] && [ "$(wc -l < "$D/root/dev/INDEX")" = 2 ] && ok "channels are independent" || bad "channels"
cp "$D/src1/nedit-1.0.0.opk" "$D/keep.opk"
printf 'X' | dd of="$D/src1/nedit-1.0.0.opk" bs=1 seek=100 conv=notrunc 2>/dev/null
expect_fail "counter-proof: same number with other content refused" $PUB "$D/src1" --channel dev --root "$D/root" --seed "$D/seed" --apply
cp "$D/keep.opk" "$D/src1/nedit-1.0.0.opk"
expect_fail "counter-proof: unknown channel refused" $PUB "$D/src1" --channel live --root "$D/root" --seed "$D/seed"
mkdir -p "$D/src3"; cp "$D/src1/nedit-1.0.0.opk" "$D/src3/"
expect_fail "counter-proof: package without signature file refused" $PUB "$D/src3" --channel hp --root "$D/root" --seed "$D/seed" --apply
$PKG rollback --channel dev --root "$D/root" >/dev/null && [ "$(wc -l < "$D/root/dev/INDEX")" = 1 ] && cmp -s "$D/root/dev/INDEX" "$D/index1" && ok "rollback restores the previous channel state" || bad "rollback"
echo "pkgone publish: $pass green, $fail red"
[ "$fail" = 0 ]
