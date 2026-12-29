#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
cd "$(dirname "$0")/../../.."
ROOT=$(pwd)

# Staged Certus build for OrientOS, see README.md in this folder.
# Usage: kernel/user/certus/build.sh [target.elf]
# Environment: CERTUS_REPO, CERTUS_REV, CERTUS_TREE (which Certus sources, tools/certus/source.sh), CERTUS_SUPPORT (ready-made rt/std trees), CERTUS_BUILD_DIR (keep the
# staging directory), CERTUS_FIRNC, CERTUS_DBG_OUT (copy of the unstripped ELF).
TARGET=${1:-$ROOT/.certus-build/certus.elf}
CERTUS_TREE=$(bash tools/certus/source.sh)
# Certus is written against its own pinned Firn, not the one OrientOS pins: its std/rt API differs.
if [ -z "${FIRN_VERSION:-}" ] && [ -f "$CERTUS_TREE/firn.toolchain" ]; then
    FIRN_VERSION=$(sed -n 's/^firn \([0-9][0-9.]*\)$/\1/p' "$CERTUS_TREE/firn.toolchain" | head -n 1)
    export FIRN_VERSION
fi
. tools/lib/firnenv.sh
FIRNC=${CERTUS_FIRNC:-$FIRNC}
# OrientOS modules that moved into uikit/ and fuiapp/: staged as plain top-level modules, imports rewritten to match.
export MOVED_MODULES="uiscale uicoord uitext uiicon uidraw uiglyph uitextat uisys svcclip svcnoti svcbus"
MOVED_RE=${MOVED_MODULES// /|}
SCRATCH=$(mktemp -d "${TMPDIR:-/tmp}/certus-build.XXXXXX")
trap 'rm -rf "$SCRATCH"' EXIT
BUILD=${CERTUS_BUILD_DIR:-$SCRATCH/build}
SUPPORT=${CERTUS_SUPPORT:-$SCRATCH/support}
export FIRNC_GC_RUNTIME=${FIRNC_GC_RUNTIME:-certus}

[ -x "$FIRNC" ] || {
    echo "no compiler: $FIRNC" >&2; exit 2; }
if [ -f "$CERTUS_TREE/lib/osum/window/backend.fi" ]; then
    LAYOUT=new
elif [ -f "$CERTUS_TREE/lib/fenster/osum.fi" ]; then
    LAYOUT=old
else
    echo "$CERTUS_TREE has no Osum backend -- wrong branch/tree?" >&2; exit 2
fi

rm -rf "$BUILD"
mkdir -p "$BUILD"

for d in "$CERTUS_TREE"/lib/*; do
    ln -sfn "$d" "$BUILD/$(basename "$d")"
done
# `rt` and `std` are the support trees of the pinned toolchain (tools/osum/support.sh in the Certus tree).
if [ -z "${CERTUS_SUPPORT:-}" ]; then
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
for sub in $(ls "$CERTUS_TREE/lib"); do
    case "$sub" in fui|rt|std|libc|window|dlg|media|osum|windows) continue ;; esac
    if [ -d "$CERTUS_TREE/lib/$sub" ] && [ -d "$FIRN_SHARED/lib/$sub" ]; then
        rm -f "$BUILD/$sub"; mkdir -p "$BUILD/$sub"
        for f in "$CERTUS_TREE/lib/$sub"/* "$FIRN_SHARED/lib/$sub"/*; do
            [ -e "$BUILD/$sub/$(basename "$f")" ] || ln -sfn "$f" "$BUILD/$sub/$(basename "$f")"
        done
    fi
done
rm -f "$BUILD/fenster" "$BUILD/libc"
cp -r "$ROOT/lib/libc" "$BUILD/libc"
# uishape: pointer-form table the Certus backend (lib/window/osum.fi) maps the CSS cursor through.
cp "$ROOT/lib/icons.fi" "$ROOT/lib/utf8.fi" "$ROOT/kernel/user/uikit/uishape.fi" "$BUILD/"
cp "$ROOT/kernel/user/ulib.fi" "$BUILD/"
rm -rf "$BUILD/host" "$BUILD/uitheme"
cp -r "$ROOT/kernel/user/fuiapp/host" "$ROOT/kernel/user/uitheme" "$BUILD/"
# The host modules live in sub-folders (window, layout, event, axtree) with unique file names; the Certus build keeps
# them in one flat `host` package, so move them up and drop the sub-folder from every import path.
for sub in window layout event axtree; do
    mv "$BUILD/host/$sub"/*.fi "$BUILD/host/" && rm -rf "$BUILD/host/$sub"
done
sed -i -E 's/^import fuiapp\.host\.(window|layout|event|axtree)\./import fuiapp.host./' "$BUILD"/host/*.fi
cp "$ROOT/kernel/user/fuiapp/hostwinp.fi" "$ROOT/kernel/user/fuiapp/hostax.fi" "$ROOT/kernel/user/fuiapp/hosthead.fi" \
   "$ROOT/kernel/user/fuiapp/hostwin.fi" "$ROOT/kernel/user/fuiapp/hoststart.fi" \
   "$ROOT/kernel/user/fuiapp/hostkey.fi" "$ROOT/kernel/user/fuiapp/hostflags.fi" "$BUILD/"
sed -i -E 's/^import fuiapp\.(host(\.[a-z]+)?)$/import \1/' "$BUILD"/host/*.fi
python3 - "$ROOT" "$BUILD" <<'PYEOF'
import os, re, shutil, sys
root, bau = sys.argv[1], sys.argv[2]
todo = ['host', 'ulib', 'hoststart']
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
for f in "$BUILD/uiscale.fi" "$BUILD/uidraw.fi" "$BUILD/uitextat.fi" "$BUILD/uiglyph.fi" "$BUILD/uisys.fi" "$BUILD/hosthead.fi" "$BUILD/hostwin.fi" "$BUILD/hoststart.fi" "$BUILD/fuib.fi" "$BUILD/fuiglyph.fi" "$BUILD"/host/*.fi "$BUILD"/uitheme/*.fi; do
    [ -f "$f" ] && sed -i -e 's/^import fuiapp\.hostwinp$/import hostwinp/' -e 's/^import fuiapp\.hostax$/import hostax/' -e 's/^import fuiapp\.hosthead$/import hosthead/' -e 's/^import fuiapp\.hostwin$/import hostwin/' -e 's/^import fuiapp\.hoststart$/import hoststart/' -e 's/^import fuiapp\.hostkey$/import hostkey/' -e 's/^import fuiapp\.hostflags$/import hostflags/' "$f"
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
if [ "$LAYOUT" = new ]; then
    for sub in window dlg media; do
        rm -f "$BUILD/$sub"
        mkdir -p "$BUILD/$sub"
        for f in "$CERTUS_TREE/lib/$sub"/*; do
            [ -e "$f" ] && ln -sfn "$f" "$BUILD/$sub/$(basename "$f")"
        done
        if [ -d "$CERTUS_TREE/lib/osum/$sub" ]; then
            for f in "$CERTUS_TREE/lib/osum/$sub"/*; do
                ln -sfn "$(readlink -f "$f")" "$BUILD/$sub/$(basename "$f")"
            done
        fi
    done
    if [ -d "$CERTUS_TREE/lib/osum/prof_os" ]; then
        rm -rf "$BUILD/prof_os"
        ln -sfn "$CERTUS_TREE/lib/osum/prof_os" "$BUILD/prof_os"
    fi
    rm -f "$BUILD/window/osum.fi" "$BUILD/window/backend.fi"
    cp "$CERTUS_TREE/lib/window/osum.fi" "$BUILD/window/osum.fi"
    ln -sfn osum.fi "$BUILD/window/backend.fi"
else
    mkdir -p "$BUILD/fenster"
    for f in "$CERTUS_TREE"/lib/fenster/*.fi; do
        ln -sfn "$f" "$BUILD/fenster/$(basename "$f")"
    done
    ln -sfn "$CERTUS_TREE/lib/fenster/osum.fi" "$BUILD/fenster/rueck.fi"
fi

find "$BUILD" -type l -name '*.fi' | while read -r link; do
    if grep -q 'as%' "$link" 2>/dev/null; then
        src=$(readlink -f "$link")
        rm -f "$link"
        sed 's/ as% / as /g' "$src" > "$link"
    fi
done
python3 "$ROOT/kernel/user/certus/entkern.py" "$BUILD" > "$BUILD/entkern.log"

cp "$CERTUS_TREE/lib/osum/certus_main.fi" "$BUILD/certus_main.fi"
(cd "$BUILD" && python3 "$ROOT/kernel/user/certus/inlineconsts.py" "$BUILD" host/*.fi uitheme/*.fi) | tee "$BUILD/inlineconsts.log"
# The OrientOS-owned modules and everything they import are resolved against OrientOS's own pin (its fUI has
# fui.comp and render.focus_ring_around), the rest of the staged tree against the pin Certus is built with.
OSUM_TOOLCHAIN=$FIRN_HOME/versions/$(sed -n 's/^firn //p' "$ROOT/firn.toolchain" | head -n 1)
[ -d "$OSUM_TOOLCHAIN/lib" ] || { echo "OrientOS toolchain missing: $OSUM_TOOLCHAIN" >&2; exit 2; }
python3 "$ROOT/kernel/user/certus/splitstems.py" "$ROOT" "$BUILD" "$OSUM_TOOLCHAIN" | tee "$BUILD/splitstems.log"
(cd "$BUILD" && python3 "$ROOT/kernel/user/certus/inlineconsts.py" "$BUILD" $(ls osa/*.fi fui/*.fi 2>/dev/null)) | tee -a "$BUILD/inlineconsts.log"
python3 "$ROOT/kernel/user/certus/qualifyaliases.py" "$BUILD" | tee "$BUILD/qualifyaliases.log"
(cd "$BUILD" && { grep -l '__bits(\|__include_str(' osa/*.fi fui/*.fi 2>/dev/null || true; } | xargs -r python3 "$ROOT/kernel/user/certus/lowerintrinsics.py" "$BUILD") | tee "$BUILD/lowerintrinsics.log"
if [ -f "$BUILD/std/deflate.fi" ] && ! grep -q 'fn inflate_limited' "$BUILD/std/deflate.fi"; then
    stddir=$(readlink -f "$BUILD/std")
    rm "$BUILD/std"
    mkdir "$BUILD/std"
    for f in "$stddir"/*; do ln -sfn "$f" "$BUILD/std/$(basename "$f")"; done
    src="$stddir/deflate.fi"
    rm "$BUILD/std/deflate.fi"
    { sed '0,/^export {/s//export {\n    inflate_limited,/' "$src"; cat "$ROOT/kernel/user/certus/shims/deflate_limited.fi"; } > "$BUILD/std/deflate.fi"
fi

cd "$BUILD"
FIRNLIB="$BUILD" "$FIRNC" -c -o "$BUILD/certus.o" certus_main.fi
as --64 -o "$BUILD/sysstub.o" "$ROOT/kernel/user/sysstub.s"
as --64 -o "$BUILD/no_loader.o" "$ROOT/kernel/user/certus/shims/no_loader.s"
ld -T "$ROOT/kernel/user/user.ld" -o "$BUILD/certus.dbg" \
    "$BUILD/certus.o" "$BUILD/sysstub.o" "$BUILD/no_loader.o"
mkdir -p "$(dirname "$TARGET")"
cp "$BUILD/certus.dbg" "$TARGET"
[ -z "${CERTUS_DBG_OUT:-}" ] || cp "$BUILD/certus.dbg" "$CERTUS_DBG_OUT"
strip --strip-all "$TARGET"

echo "certus: $(stat -c%s "$TARGET") bytes -> $TARGET"
