#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Stages the Certus WASM runtime (sources: tools/certus/source.sh) + Certus rt/std + OrientOS host + kernel/user/wasmhost/*.fi
# into one lean static OrientOS ELF (no browser UI).
set -euo pipefail
cd "$(dirname "$0")/../../.."
ROOT=$(pwd)

TARGET=${1:-$ROOT/.wasmhost-build/wasmhost.elf}
CERTUS_TREE=$(bash tools/certus/source.sh)
if [ -z "${FIRN_VERSION:-}" ] && [ -f "$CERTUS_TREE/firn.toolchain" ]; then
    FIRN_VERSION=$(sed -n 's/^firn \([0-9][0-9.]*\)$/\1/p' "$CERTUS_TREE/firn.toolchain" | head -n 1)
    export FIRN_VERSION
fi
. tools/lib/firnenv.sh
FIRNC=${WASMHOST_FIRNC:-$FIRNC}
export MOVED_MODULES="uiscale uicoord uitext uiicon uidraw uiglyph uitextat uisys svcclip svcnoti svcbus"
MOVED_RE=${MOVED_MODULES// /|}
SCRATCH=$(mktemp -d "${TMPDIR:-/tmp}/wasmhost-build.XXXXXX")
trap 'rm -rf "$SCRATCH"' EXIT
BUILD=${WASMHOST_BUILD_DIR:-$SCRATCH/build}
SUPPORT=${WASMHOST_SUPPORT:-$SCRATCH/support}
export FIRNC_GC_RUNTIME=${FIRNC_GC_RUNTIME:-certus}

[ -d "$CERTUS_TREE/lib/wasm" ] || { echo "no WASM runtime in $CERTUS_TREE/lib/wasm" >&2; exit 2; }
[ -x "$FIRNC" ] || { echo "no compiler: $FIRNC" >&2; exit 2; }

rm -rf "$BUILD"
mkdir -p "$BUILD"

# Link only the WASM runtime from Certus (no browser/DOM/CSS/JS).
ln -sfn "$CERTUS_TREE/lib/wasm" "$BUILD/wasm"
# lib/wasm imports thr.sys (futex) since the Threads commit.
ln -sfn "$CERTUS_TREE/lib/thr" "$BUILD/thr"

if [ -z "${WASMHOST_SUPPORT:-}" ]; then
    bash "$CERTUS_TREE/tools/osum/support.sh" "$SUPPORT" >&2
fi
for tree in rt:.rt-win std:.std-win; do
    [ -d "$SUPPORT/${tree#*:}" ] || { echo "support tree $SUPPORT/${tree#*:} missing" >&2; exit 2; }
    ln -sfn "$SUPPORT/${tree#*:}" "$BUILD/${tree%%:*}"
done
FIRN_SHARED=${FIRN_SHARED:-$FIRN_TOOLCHAIN}
if [ -d "$FIRN_SHARED/lib" ]; then
    for d in "$FIRN_SHARED"/lib/*; do
        [ -e "$BUILD/$(basename "$d")" ] || ln -sfn "$d" "$BUILD/$(basename "$d")"
    done
fi

rm -rf "$BUILD/libc" "$BUILD/host" "$BUILD/uitheme"
cp -r "$ROOT/lib/libc" "$BUILD/libc"
cp "$ROOT/lib/icons.fi" "$ROOT/lib/utf8.fi" "$ROOT/kernel/user/uikit/uishape.fi" "$BUILD/"
cp "$ROOT/kernel/user/ulib.fi" "$BUILD/"
cp -r "$ROOT/kernel/user/fuiapp/host" "$ROOT/kernel/user/uitheme" "$BUILD/"
for sub in window layout event axtree; do
    mv "$BUILD/host/$sub"/*.fi "$BUILD/host/" && rm -rf "$BUILD/host/$sub"
done
sed -i -E 's/^import fuiapp\.host\.(window|layout|event|axtree)\./import fuiapp.host./' "$BUILD"/host/*.fi
cp "$ROOT/kernel/user/fuiapp/hostwinp.fi" "$ROOT/kernel/user/fuiapp/hostax.fi" "$ROOT/kernel/user/fuiapp/hosthead.fi" \
   "$ROOT/kernel/user/fuiapp/hostwin.fi" "$ROOT/kernel/user/fuiapp/hoststart.fi" \
   "$ROOT/kernel/user/fuiapp/hostkey.fi" "$ROOT/kernel/user/fuiapp/hostflags.fi" \
   "$ROOT/kernel/user/fuiapp/svcclip.fi" "$BUILD/"
sed -i -E 's/^import fuiapp\.(host(\.[a-z]+)?)$/import \1/' "$BUILD"/host/*.fi

python3 - "$ROOT" "$BUILD" <<'PYEOF'
import os, re, shutil, sys
root, bau = sys.argv[1], sys.argv[2]
todo = ['host', 'ulib', 'hoststart', 'svcclip']
seen = set(todo)
MOVED = os.environ['MOVED_MODULES'].split()
def sources(name):
    paths = [p for p in [os.path.join(bau, name + '.fi')] if os.path.exists(p)]
    if name in ('host', 'uitheme'):
        d = os.path.join(bau, name)
        paths += [os.path.join(d, f) for f in sorted(os.listdir(d)) if f.endswith('.fi')]
    return paths
while todo:
    name = todo.pop()
    lines = [l for p in sources(name) for l in open(p, encoding='latin1')]
    for line in lines:
        m = re.match(r'import ((?:uikit\.|fuiapp\.)?)([a-z0-9_]+)\s*$', line)
        if not m or m.group(2) in seen or (m.group(1) and m.group(2) not in MOVED):
            continue
        mod = m.group(2)
        seen.add(mod)
        for d in ('kernel/user', 'kernel/user/uikit', 'kernel/user/fuiapp', 'lib'):
            src = os.path.join(root, d, mod + '.fi')
            if os.path.exists(src):
                if not os.path.exists(os.path.join(bau, mod + '.fi')):
                    shutil.copy(src, os.path.join(bau, mod + '.fi'))
                todo.append(mod)
                break
PYEOF

for f in "$BUILD/uiscale.fi" "$BUILD/uidraw.fi" "$BUILD/uitextat.fi" "$BUILD/uiglyph.fi" "$BUILD/uisys.fi" \
         "$BUILD/hosthead.fi" "$BUILD/hostwin.fi" "$BUILD/hoststart.fi" "$BUILD/fuib.fi" "$BUILD/fuiglyph.fi" \
         "$BUILD/svcclip.fi" "$BUILD"/host/*.fi "$BUILD"/uitheme/*.fi; do
    [ -f "$f" ] && sed -i \
        -e 's/^import fuiapp\.hostwinp$/import hostwinp/' \
        -e 's/^import fuiapp\.hostax$/import hostax/' \
        -e 's/^import fuiapp\.hosthead$/import hosthead/' \
        -e 's/^import fuiapp\.hostwin$/import hostwin/' \
        -e 's/^import fuiapp\.hoststart$/import hoststart/' \
        -e 's/^import fuiapp\.hostkey$/import hostkey/' \
        -e 's/^import fuiapp\.hostflags$/import hostflags/' "$f"
done
for f in "$BUILD"/*.fi "$BUILD"/host/*.fi "$BUILD"/uitheme/*.fi; do
    [ -f "$f" ] && [ ! -L "$f" ] && sed -i -E "s/^import (uikit|fuiapp)\.($MOVED_RE)[[:space:]]*\$/import \2/" "$f"
done
if [ -f "$BUILD/msg.fi" ]; then
    mv "$BUILD/msg.fi" "$BUILD/osmsg.fi"
    for f in "$BUILD"/*.fi "$BUILD"/host/*.fi "$BUILD"/uitheme/*.fi; do
        [ -f "$f" ] && [ ! -L "$f" ] && grep -q '^import msg[[:space:]]*$' "$f" || continue
        sed -i -e 's/^import msg[[:space:]]*$/import osmsg/' -e 's/\bmsg\./osmsg./g' "$f"
    done
fi

# Copy wasmhost modules into the staged root.
cp "$ROOT/kernel/user/wasmhost"/wh_*.fi "$BUILD/"
# The cache key must change with the compiler: hash every runtime source, not just the host's own files.
COMPILER_ID=$(cat "$CERTUS_TREE"/lib/wasm/*.fi | sha256sum | cut -c1-16)
sed -i "s/^const COMPILER_ID: u64 = .*/const COMPILER_ID: u64 = 0x$COMPILER_ID/" "$BUILD/wh_buildid.fi"
cp "$BUILD/wh_main.fi" "$BUILD/certus_main.fi"

find "$BUILD" -type l -name '*.fi' | while read -r link; do
    if grep -q 'as%' "$link" 2>/dev/null; then
        src=$(readlink -f "$link")
        rm -f "$link"
        sed 's/ as% / as /g' "$src" > "$link"
    fi
done

python3 "$ROOT/kernel/user/certus/entkern.py" "$BUILD" > "$BUILD/entkern.log"
(cd "$BUILD" && python3 "$ROOT/kernel/user/certus/inlineconsts.py" "$BUILD" host/*.fi uitheme/*.fi) > "$BUILD/inlineconsts.log"
OSUM_TOOLCHAIN=$FIRN_HOME/versions/$(sed -n 's/^firn //p' "$ROOT/firn.toolchain" | head -n 1)
[ -d "$OSUM_TOOLCHAIN/lib" ] || { echo "OrientOS toolchain missing: $OSUM_TOOLCHAIN" >&2; exit 2; }
python3 "$ROOT/kernel/user/certus/splitstems.py" "$ROOT" "$BUILD" "$OSUM_TOOLCHAIN" > "$BUILD/splitstems.log"
(cd "$BUILD" && python3 "$ROOT/kernel/user/certus/inlineconsts.py" "$BUILD" $(ls osa/*.fi fui/*.fi 2>/dev/null)) >> "$BUILD/inlineconsts.log"
(cd "$BUILD" && { grep -l '__bits(\|__include_str(' osa/*.fi fui/*.fi 2>/dev/null || true; } | xargs -r python3 "$ROOT/kernel/user/certus/lowerintrinsics.py" "$BUILD") > "$BUILD/lowerintrinsics.log"

cd "$BUILD"
FIRNLIB="$BUILD" "$FIRNC" -c -o "$BUILD/wasmhost.o" certus_main.fi
as --64 -o "$BUILD/sysstub.o" "$ROOT/kernel/user/sysstub.s"
ld -T "$ROOT/kernel/user/user.ld" -o "$BUILD/wasmhost.dbg" \
    "$BUILD/wasmhost.o" "$BUILD/sysstub.o"
mkdir -p "$(dirname "$TARGET")"
cp "$BUILD/wasmhost.dbg" "$TARGET"
strip --strip-all "$TARGET"

echo "wasmhost: $(stat -c%s "$TARGET") bytes -> $TARGET"
