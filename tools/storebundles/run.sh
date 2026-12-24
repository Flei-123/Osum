#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate: store release rule for preinstalled apps. check-bundles.sh must pass on a feed that holds the
# build of this checkout and must fail (counter-proofs) on stale content, a version mismatch between INDEX
# and package, and a missing app; publish-bundles.sh --dry must skip an unchanged app and rebuild a stale one.
# Uses the real build of one small app (calc) and a throw-away feed directory; the live store is not touched.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
APP=calc
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

. tools/store/bundlelib.sh
OPK=$(python3 tools/lib/opkpfad.py)
ABI=$(bash tools/store/kernel-abi.sh)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

echo "== 1. build + package =="
bundle_build "$APP" "$WORK" || { bad "$APP does not build"; echo "STOREBUNDLES: $pass passed, $fail failed"; exit 1; }
BUILD=$(bundle_content_sha "$APP" "$WORK")
VERSION=$(bundle_version "$APP")
make_feed() { # <feed dir> <build stamped in the package> <version in INDEX> <version in package> [<INFO version>]
    local feed=$1/aktuell
    mkdir -p "$feed"
    stamp_info "$ROOT/assets/apps/$APP.osp/INFO" "${5:-$4}" "$1/INFO"
    cat > "$1/recipe" <<EOF
name=$APP
version=$4
titel=Gate
info=gate
keys=gate
handle=fenster
abi=$ABI
build=$2
datei=start $WORK/$APP/bin/$(cat "$WORK/$APP/prog").elf
datei=INFO $1/INFO
datei=symbol $WORK/$APP/symbol
EOF
    python3 "$OPK" bauen "$1/recipe" -o "$feed/$APP-$4.opk" > /dev/null
    printf '%s\t%s\tsha\t1\t%s\tx86_64\n' "$APP" "$3" "$APP-$4.opk" > "$feed/INDEX"
}
[ -n "$BUILD" ] && ok "content sha computed (${BUILD:0:12})" || bad "content sha empty"
case "$VERSION" in
    *.*.*.[0-9]*) ok "release version $VERSION = INFO version + commit count" ;;
    *) bad "release version $VERSION has no commit count suffix" ;;
esac

echo "== 2. check-bundles.sh =="
make_feed "$WORK/good" "$BUILD" "$VERSION" "$VERSION"
FEED_ROOT=$WORK/good bash tools/store/check-bundles.sh "$APP" > "$WORK/good.txt" 2>&1 \
    && ok "feed with the build of HEAD passes" || { bad "good feed fails"; sed 's/^/        /' "$WORK/good.txt"; }
make_feed "$WORK/stale" "0000000000000000000000000000000000000000000000000000000000000000" "1.0.0.1" "1.0.0.1"
FEED_ROOT=$WORK/stale bash tools/store/check-bundles.sh "$APP" > "$WORK/stale.txt" 2>&1 \
    && bad "counter-proof: stale build passes" || ok "counter-proof: stale build fails"
make_feed "$WORK/skew" "$BUILD" "9.9.9" "$VERSION"
FEED_ROOT=$WORK/skew bash tools/store/check-bundles.sh "$APP" > "$WORK/skew.txt" 2>&1 \
    && bad "counter-proof: INDEX/package version skew passes" || ok "counter-proof: INDEX/package version skew fails"
make_feed "$WORK/oldinfo" "$BUILD" "$VERSION" "$VERSION" "$(info_value "$ROOT/assets/apps/$APP.osp/INFO" version)"
FEED_ROOT=$WORK/oldinfo bash tools/store/check-bundles.sh "$APP" > "$WORK/oldinfo.txt" 2>&1 \
    && bad "counter-proof: package INFO still at the image version passes" || ok "counter-proof: package INFO at the image version fails"
mkdir -p "$WORK/empty/aktuell"; : > "$WORK/empty/aktuell/INDEX"
FEED_ROOT=$WORK/empty bash tools/store/check-bundles.sh "$APP" > "$WORK/empty.txt" 2>&1 \
    && bad "counter-proof: missing app passes" || ok "counter-proof: missing app fails"

echo "== 3. publish-bundles.sh --dry =="
FEED_ROOT=$WORK/good bash tools/store/publish-bundles.sh --dry "$APP" > "$WORK/dry-same.txt" 2>&1
grep -q "$APP unchanged" "$WORK/dry-same.txt" && ok "unchanged content is skipped" || { bad "unchanged content not skipped"; cat "$WORK/dry-same.txt"; }
FEED_ROOT=$WORK/stale bash tools/store/publish-bundles.sh --dry "$APP" > "$WORK/dry-stale.txt" 2>&1
grep -q "$APP $VERSION .* built" "$WORK/dry-stale.txt" && ok "stale content is packaged with version $VERSION" || { bad "stale content not packaged"; cat "$WORK/dry-stale.txt"; }

. tools/storebundles/splitfeed.sh

echo "STOREBUNDLES: $pass passed, $fail failed"
[ "$fail" = 0 ]
