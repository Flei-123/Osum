#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/otapublish/run.sh -- dry-run test of tools/ota/publish.sh (host only, no QEMU).
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok() { PASS=$((PASS + 1)); echo "ok   $1"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL $1"; }
expect_ok() { local name=$1; shift; if "$@" > "$T/out" 2>&1; then ok "$name"; else bad "$name"; tail -3 "$T/out"; fi; }
expect_fail() { local name=$1; shift; if "$@" > "$T/out" 2>&1; then bad "$name"; else ok "$name"; fi; }

head -c 32 /dev/urandom > "$T/secret.key"
mkdir -p "$T/img"
{ echo "osum abcdef0"; head -c 20000 /dev/urandom; } > "$T/img/osum.mb"
printf 'notes\n' > "$T/notes.txt"

stand() {
    local tag=$1 feed=$T/feed$1; shift
    python3 tools/ota/publish_system.py "$T/img" "$feed" dev --key "$T/secret.key" --count 7 --gz \
        --notes "$T/notes.txt" --name test "$@" > "$T/pub.log" 2>&1 || { echo "stand build failed"; tail -3 "$T/pub.log"; return 1; }
    cp "$feed/system/dev/schluessel.pub" "$T/pub$tag"
    echo "$feed/system/dev"
}
verify() { bash tools/ota/publish.sh --stand "$1" --pub "$2"; }

GOOD=$(stand good)
expect_ok "good stand verifies" verify "$GOOD" "$T/pubgood"
verify "$GOOD" "$T/pubgood" > "$T/report" 2>&1
KHASH=$(sha256sum "$T/img/osum.mb" | cut -d' ' -f1)
grep -q "$KHASH" "$T/report" && ok "report lists the kernel hash" || bad "report lists the kernel hash"
grep -q "kernel-7.mb" "$T/report" && ok "report lists the package file" || bad "report lists the package file"
grep -q "target .*/system/dev" "$T/report" && ok "report names the target path" || bad "report names the target path"

BADSIG=$(stand badsig --bad-sig)
expect_fail "broken signature aborts" verify "$BADSIG" "$T/pubbadsig"
grep -q "signature INVALID" "$T/out" && ok "broken signature is named" || bad "broken signature is named"

BADHASH=$(stand badhash --bad-hash)
expect_fail "wrong file hash aborts" verify "$BADHASH" "$T/pubbadhash"

TAMPER=$(stand tamper)
printf 'x' | dd of="$TAMPER/kernel-7.mb" bs=1 seek=100 conv=notrunc 2> /dev/null
expect_fail "tampered kernel aborts" verify "$TAMPER" "$T/pubtamper"

OTHERKEY=$(stand other)
head -c 32 /dev/urandom > "$T/secret2.key"
python3 -c "
import sys; sys.path.insert(0, 'tools/ota'); import listing
print(end='', file=sys.stderr)
open(sys.argv[1], 'wb').write(listing.load_opk().ed25519_public(open(sys.argv[2], 'rb').read()))" "$T/pubother" "$T/secret2.key"
expect_fail "foreign key aborts" verify "$OTHERKEY" "$T/pubother"

# Driver packages: the shipped kernel trusts the release key only, anything else would leave a device without the driver.
mkdir -p "$T/keys"
for k in shipped other; do head -c 32 /dev/urandom > "$T/keys/$k.seed"; done
python3 -c "
import sys; sys.path.insert(0, 'tools/module'); import mkomod
print(mkomod.pubkey(open(sys.argv[1], 'rb').read()).hex())" "$T/keys/shipped.seed" > "$T/keys/shipped.keys"
printf 'module body' > "$T/keys/body"
drivers() { # <dir> <manifest seed> <module seed>
    python3 - "$T/keys/body" "$1/demo" "$2" "$3" <<'EOS'
import os, sys
sys.path.insert(0, "tools/module")
import mkomod
body, package = open(sys.argv[1], "rb").read(), sys.argv[2]
manifest_seed, module_seed = (open(p, "rb").read() for p in sys.argv[3:5])
manifest = b"name=demo\nversion=1\nmodule=demo.omod\n"
os.makedirs(package)
for name, data in (("driver.inf", manifest), ("driver.inf.sig", mkomod.ed25519_sign(manifest_seed, manifest)),
                   ("demo.omod", body + mkomod.ed25519_sign(module_seed, body))):
    open(os.path.join(package, name), "wb").write(data)
EOS
}
drivers "$T/drv-good" "$T/keys/shipped.seed" "$T/keys/shipped.seed"
drivers "$T/drv-badinf" "$T/keys/other.seed" "$T/keys/shipped.seed"
drivers "$T/drv-badmod" "$T/keys/shipped.seed" "$T/keys/other.seed"
expect_ok "drivers signed with the kernel's key are published" stand drv --drivers "$T/drv-good" --module-keys "$T/keys/shipped.keys"
expect_fail "a manifest signed with another key is refused" stand badinf --drivers "$T/drv-badinf" --module-keys "$T/keys/shipped.keys"
expect_fail "a module signed with another key is refused" stand badmod --drivers "$T/drv-badmod" --module-keys "$T/keys/shipped.keys"
expect_fail "without --module-keys only the release key counts" stand strict --drivers "$T/drv-good"
grep -q "not signed by an accepted key" "$T/pub.log" && ok "the refusal names the signature" || bad "the refusal names the signature"
grep -q "^export OSUM_MODULE_SEED=.*seed release" tools/ota/feed-dev.sh && ok "the feed signs its drivers with the release key" || bad "the feed signs its drivers with the release key"

expect_fail "--apply with --stand is refused" bash tools/ota/publish.sh --stand "$GOOD" --pub "$T/pubgood" --apply

mkdir -p "$T/livefeed/aktuell"
cp "$T/pubgood" "$T/livefeed/aktuell/schluessel.pub"
BEFORE=$(find "$T/livefeed" -type f | sort | xargs sha256sum | sha256sum)
expect_fail "missing HP_BASE aborts the dry run" env FEED_DIR="$T/livefeed" HP_BASE="$T/nobase" bash tools/ota/publish.sh
grep -q "HP_BASE .* missing\|signing bundle" "$T/out" && ok "prerequisite failure is named" || bad "prerequisite failure is named"
expect_fail "missing HP_BASE aborts --apply" env FEED_DIR="$T/livefeed" HP_BASE="$T/nobase" bash tools/ota/publish.sh --apply
AFTER=$(find "$T/livefeed" -type f | sort | xargs sha256sum | sha256sum)
[ "$BEFORE" = "$AFTER" ] && ok "feed dir untouched" || bad "feed dir untouched"

echo "OTAPUBLISH: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
