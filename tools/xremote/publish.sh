#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# usage: tools/xremote/publish.sh <freeviewer-host-binary> <package-version> ["<note>"]
#   One command from a new Linux host build to the live OrientOS store: checks the binary, builds
#   xremote.opk, adds it to the catalog, signs, puts it into the device feed, verifies over https
#   and runs the storecat gate. Any failure exits non-zero; nothing is printed from key material.
#   Env: XR_DIR (staged system dir, default /root/jarvis/data/orientos-xremote/system; needs libgcc_s.so.1)
#        STORE_DIR (/srv/store)  FEED_URL (https://store.fleitec.com/osum/aktuell)
#        PUBLISH_DRY=1  stop after the build and the checks, leave the live store untouched
set -euo pipefail
cd "$(dirname "$0")/../.."
HOST=${1:?usage: publish.sh <freeviewer-host-binary> <package-version> [note]}
VERSION=${2:?usage: publish.sh <freeviewer-host-binary> <package-version> [note]}
NOTE=${3:-"X-Remote host $VERSION"}
XR_DIR=${XR_DIR:-/root/jarvis/data/orientos-xremote/system}
STORE_DIR=${STORE_DIR:-/srv/store}
FEED_URL=${FEED_URL:-https://store.fleitec.com/osum/aktuell}
FEED_INDEX=$STORE_DIR/osum/aktuell/INDEX
STORE_TOOL=/root/orientstore/werkzeug/store
SMOKE_TIMEOUT=15
fail() { echo "xremote publish: $*" >&2; exit 1; }
step() { echo "xremote publish: $*"; }

[[ $VERSION =~ ^[0-9]+(\.[0-9]+){1,3}$ ]] || fail "version '$VERSION' is not numeric dotted"
[ -s "$HOST" ] || fail "binary $HOST missing"
[ -s "$XR_DIR/libgcc_s.so.1" ] || fail "$XR_DIR/libgcc_s.so.1 missing"

check_binary() {
    local info
    info=$(file -b "$HOST")
    case "$info" in
        "ELF 64-bit LSB"*"x86-64"*) ;;
        *) fail "not an ELF x86_64 binary: $info" ;;
    esac
    # The guest has no glibc: the interpreter must be musl (or the binary static).
    case "$info" in
        *"interpreter /lib/ld-musl-x86_64.so.1"*|*"statically linked"*|*"static-pie linked"*) ;;
        *) fail "needs glibc or an unknown loader, build for x86_64-unknown-linux-musl: $info" ;;
    esac
}

smoke_run() {
    local out
    # Same musl loader and libgcc_s the guest ships, so a missing symbol fails here and not on a device.
    out=$(timeout "$SMOKE_TIMEOUT" assets/musl/ld-musl-x86_64.so.1 --library-path "$XR_DIR" "$HOST" --version 2>&1) \
        || fail "'freeviewer-host --version' failed: $(echo "$out" | head -2)"
    step "binary runs: $(echo "$out" | head -1)"
}

# The feed version is compared as a dotted number, not as text (0.10 > 0.9).
check_newer() {
    local current
    current=$(awk -F'\t' '$1=="xremote"{print $2}' "$FEED_INDEX")
    [ -n "$current" ] || fail "no xremote line in $FEED_INDEX"
    python3 -I - "$current" "$VERSION" <<'PYEOF' || fail "version $VERSION is not newer than the feed version $current"
import sys
parse = lambda v: tuple(int(p) for p in v.split("."))
sys.exit(0 if parse(sys.argv[2]) > parse(sys.argv[1]) else 1)
PYEOF
    step "feed has $current, publishing $VERSION"
}

check_https() {
    local name=xremote-$VERSION.opk line code
    line=$(curl -fsS --max-time 30 "$FEED_URL/INDEX" | awk -F'\t' '$1=="xremote"') || fail "cannot fetch $FEED_URL/INDEX"
    [ "$(printf '%s' "$line" | cut -f2)" = "$VERSION" ] || fail "https INDEX shows '$line'"
    for f in "$name" "$name.sig" INDEX.sig; do
        code=$(curl -s -o /dev/null -w '%{http_code}' -I --max-time 30 "$FEED_URL/$f")
        [ "$code" = 200 ] || fail "$FEED_URL/$f answers $code"
    done
    step "https ok: INDEX line, $name, .sig files"
}

check_binary
smoke_run
check_newer

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
# stage.sh reads the binary from XR_DIR; use a private copy so the shared dir is never half-updated.
mkdir -p "$WORK/system"
cp "$HOST" "$WORK/system/freeviewer-host"
cp "$XR_DIR/libgcc_s.so.1" "$WORK/system/"
step "building xremote.opk"
XR_DIR="$WORK/system" XR_VERSION=$VERSION XR_OPK_OUT="$WORK/xremote.opk" \
    bash tools/xremote/stage.sh "$WORK/root" > "$WORK/stage.log" 2>&1 || { tail -20 "$WORK/stage.log" >&2; fail "stage.sh failed"; }
[ -s "$WORK/xremote.opk" ] || fail "no xremote.opk produced"

if [ -n "${PUBLISH_DRY:-}" ]; then
    step "dry run ok: package $(stat -c %s "$WORK/xremote.opk") bytes, live store untouched"
    exit 0
fi

step "catalog + signature"
ORIENTSTORE_REPO=$STORE_DIR python3 "$STORE_TOOL" add "$WORK/xremote.opk" > "$WORK/add.log" 2>&1 \
    || { tail -10 "$WORK/add.log" >&2; fail "store add failed"; }
bash tools/store/sign-speicher.sh > "$WORK/sign.log" 2>&1 || { tail -5 "$WORK/sign.log" >&2; fail "signing failed"; }
step "feed"
bash tools/store/opk-feed-live.sh "$WORK/xremote.opk" "$NOTE" > "$WORK/feed.log" 2>&1 \
    || { tail -10 "$WORK/feed.log" >&2; fail "feed publish failed"; }
check_https
step "gate storecat"
bash tools/qa/gates.sh --only storecat --run > "$WORK/gate.log" 2>&1 || { tail -15 "$WORK/gate.log" >&2; fail "gate storecat is red"; }
step "done: xremote $VERSION is live"
