#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
cd "$(dirname "$0")/../../.."
ROOT=$(pwd)

ZIEL=${1:-$ROOT/.certus-bau/certus.elf}
CERTUS_REPO=${CERTUS_REPO:-/root/certus-ui}
. tools/lib/firnenv.sh
FIRNC=${CERTUS_FIRNC:-$FIRNC}
if [ -n "${CERTUS_BAU:-}" ]; then
    BAU=$CERTUS_BAU
else
    BAU=$(mktemp -d "${TMPDIR:-/tmp}/certus-bau.XXXXXX")
    trap 'rm -rf "$BAU"' EXIT
fi
export FIRNC_GC_RUNTIME=${FIRNC_GC_RUNTIME:-certus}

[ -d "$CERTUS_REPO/lib/browser" ] || {
    echo "no Certus tree in $CERTUS_REPO (set CERTUS_REPO)" >&2; exit 2; }
[ -x "$FIRNC" ] || {
    echo "no compiler: $FIRNC" >&2; exit 2; }
if [ -f "$CERTUS_REPO/lib/osum/window/backend.fi" ]; then
    LAYOUT=new
elif [ -f "$CERTUS_REPO/lib/fenster/osum.fi" ]; then
    LAYOUT=old
else
    echo "$CERTUS_REPO has no Osum backend -- wrong branch/tree?" >&2; exit 2
fi

rm -rf "$BAU"
mkdir -p "$BAU"

for d in "$CERTUS_REPO"/lib/*; do
    ln -sfn "$d" "$BAU/$(basename "$d")"
done
# Certus ships its patched std (ECDH etc.) as vendor/std-win; rt comes from the pinned toolchain.
# The old target/win/rt snapshot is far behind the toolchain (no rt.buf_swap) and must not be used.
# The std tree is the toolchain's, with Certus' patched modules linked over it.
rm -f "$BAU/std"
mkdir -p "$BAU/std"
for f in "${FIRN_SHARED:-$FIRN_TOOLCHAIN}"/lib/std/* "$CERTUS_REPO"/vendor/std-win/*; do
    [ -e "$f" ] && ln -sfn "$(readlink -f "$f")" "$BAU/std/$(basename "$f")"
done
FIRN_SHARED=${FIRN_SHARED:-$FIRN_TOOLCHAIN}
if [ -d "$FIRN_SHARED/lib" ]; then
    for d in "$FIRN_SHARED"/lib/*; do
        [ -e "$BAU/$(basename "$d")" ] || ln -sfn "$d" "$BAU/$(basename "$d")"
    done
fi
for sub in $(ls "$CERTUS_REPO/lib"); do
    case "$sub" in fui|rt|std|libc|window|dlg|media|osum|windows) continue ;; esac
    if [ -d "$CERTUS_REPO/lib/$sub" ] && [ -d "$FIRN_SHARED/lib/$sub" ]; then
        rm -f "$BAU/$sub"; mkdir -p "$BAU/$sub"
        for f in "$CERTUS_REPO/lib/$sub"/* "$FIRN_SHARED/lib/$sub"/*; do
            [ -e "$BAU/$sub/$(basename "$f")" ] || ln -sfn "$f" "$BAU/$sub/$(basename "$f")"
        done
    fi
done
rm -f "$BAU/fenster" "$BAU/libc"
cp -r "$ROOT/lib/libc" "$BAU/libc"
cp "$ROOT/lib/icons.fi" "$ROOT/lib/utf8.fi" "$BAU/"
cp "$ROOT/kernel/user/uikit/uishape.fi" "$BAU/"
mkdir -p "$BAU/fui"
cp "$ROOT/lib/fui/comp.fi" "$BAU/fui/"
cp "$ROOT/kernel/user/ulib.fi" "$BAU/"
rm -rf "$BAU/host" "$BAU/uitheme"
cp -r "$ROOT/kernel/user/uitheme" "$BAU/"
# The host modules live in sub folders (axtree, event, layout, window); the Certus build tools expect
# one flat host/ folder, so copy them flat (module names are unique) and drop the sub folder from imports.
mkdir -p "$BAU/host"
find "$ROOT/kernel/user/fuiapp/host" -name '*.fi' -exec cp {} "$BAU/host/" \;
sed -i -E 's/^import fuiapp\.host\.(axtree|event|layout|window)\./import fuiapp.host./' "$BAU"/host/*.fi
cp "$ROOT/kernel/user/fuiapp/hostwinp.fi" "$ROOT/kernel/user/fuiapp/hostax.fi" "$ROOT/kernel/user/fuiapp/hosthead.fi" \
   "$ROOT/kernel/user/fuiapp/hostwin.fi" "$ROOT/kernel/user/fuiapp/hoststart.fi" \
   "$ROOT/kernel/user/fuiapp/hostkey.fi" "$ROOT/kernel/user/fuiapp/hostflags.fi" "$BAU/"
sed -i -E 's/^import fuiapp\.(host(\.[a-z]+)?)$/import \1/' "$BAU"/host/*.fi
python3 - "$ROOT" "$BAU" <<'PYEOF'
import os, re, shutil, sys
root, bau = sys.argv[1], sys.argv[2]
todo = ['host', 'ulib', 'hoststart']
seen = set(todo)
MOVED = ('uiscale', 'uitext', 'uiicon', 'uidraw', 'uiglyph', 'uitextat', 'uisys', 'svcclip', 'svcnoti', 'svcbus')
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
for f in "$BAU/uiscale.fi" "$BAU/uidraw.fi" "$BAU/uitextat.fi" "$BAU/uiglyph.fi" "$BAU/uisys.fi" "$BAU/hosthead.fi" "$BAU/hostwin.fi" "$BAU/hoststart.fi" "$BAU/fuib.fi" "$BAU/fuiglyph.fi" "$BAU"/host/*.fi "$BAU"/uitheme/*.fi; do
    [ -f "$f" ] && sed -i -e 's/^import fuiapp\.hostwinp$/import hostwinp/' -e 's/^import fuiapp\.hostax$/import hostax/' -e 's/^import fuiapp\.hosthead$/import hosthead/' -e 's/^import fuiapp\.hostwin$/import hostwin/' -e 's/^import fuiapp\.hoststart$/import hoststart/' -e 's/^import fuiapp\.hostkey$/import hostkey/' -e 's/^import fuiapp\.hostflags$/import hostflags/' "$f"
done
for f in "$BAU"/*.fi "$BAU"/host/*.fi "$BAU"/uitheme/*.fi; do
    [ -f "$f" ] && [ ! -L "$f" ] && sed -i -E 's/^import (uikit|fuiapp)\.(uiscale|uitext|uiicon|uidraw|uiglyph|uitextat|uisys|svcclip|svcnoti|svcbus)[[:space:]]*$/import \2/' "$f"
done
if [ -f "$BAU/msg.fi" ]; then
    mv "$BAU/msg.fi" "$BAU/osmsg.fi"
    for f in "$BAU"/*.fi "$BAU"/host/*.fi "$BAU"/uitheme/*.fi; do
        [ -f "$f" ] && [ ! -L "$f" ] && grep -q '^import msg[[:space:]]*$' "$f" || continue
        sed -i -e 's/^import msg[[:space:]]*$/import osmsg/' -e 's/\bmsg\./osmsg./g' "$f"
    done
fi
if [ "$LAYOUT" = new ]; then
    for sub in window dlg media; do
        rm -f "$BAU/$sub"
        mkdir -p "$BAU/$sub"
        for f in "$CERTUS_REPO/lib/$sub"/*; do
            [ -e "$f" ] && ln -sfn "$f" "$BAU/$sub/$(basename "$f")"
        done
        if [ -d "$CERTUS_REPO/lib/osum/$sub" ]; then
            for f in "$CERTUS_REPO/lib/osum/$sub"/*; do
                ln -sfn "$(readlink -f "$f")" "$BAU/$sub/$(basename "$f")"
            done
        fi
    done
    if [ -d "$CERTUS_REPO/lib/osum/prof_os" ]; then
        rm -rf "$BAU/prof_os"
        ln -sfn "$CERTUS_REPO/lib/osum/prof_os" "$BAU/prof_os"
    fi
    rm -f "$BAU/window/osum.fi" "$BAU/window/backend.fi"
    cp "$CERTUS_REPO/lib/window/osum.fi" "$BAU/window/osum.fi"
    ln -sfn osum.fi "$BAU/window/backend.fi"
else
    mkdir -p "$BAU/fenster"
    for f in "$CERTUS_REPO"/lib/fenster/*.fi; do
        ln -sfn "$f" "$BAU/fenster/$(basename "$f")"
    done
    ln -sfn "$CERTUS_REPO/lib/fenster/osum.fi" "$BAU/fenster/rueck.fi"
fi

find "$BAU" -type l -name '*.fi' | while read -r link; do
    if grep -q 'as%' "$link" 2>/dev/null; then
        src=$(readlink -f "$link")
        rm -f "$link"
        sed 's/ as% / as /g' "$src" > "$link"
    fi
done
python3 "$ROOT/kernel/user/certus/entkern.py" "$BAU" > "$BAU/entkern.log"

cp "$CERTUS_REPO/lib/osum/certus_main.fi" "$BAU/certus_main.fi"
(cd "$BAU" && python3 "$ROOT/kernel/user/certus/inlineconsts.py" "$BAU" host/*.fi uitheme/*.fi) | tee "$BAU/inlineconsts.log"
python3 "$ROOT/kernel/user/certus/splitstems.py" "$ROOT" "$BAU" "$FIRN_TOOLCHAIN" | tee "$BAU/splitstems.log"
(cd "$BAU" && python3 "$ROOT/kernel/user/certus/inlineconsts.py" "$BAU" $(ls osa/*.fi fui/*.fi 2>/dev/null)) | tee -a "$BAU/inlineconsts.log"
(cd "$BAU" && { grep -l '__bits(\|__include_str(' osa/*.fi fui/*.fi 2>/dev/null || true; } | xargs -r python3 "$ROOT/kernel/user/certus/lowerintrinsics.py" "$BAU") | tee "$BAU/lowerintrinsics.log"
if [ -f "$BAU/std/deflate.fi" ] && ! grep -q 'fn inflate_limited' "$BAU/std/deflate.fi"; then
    src=$(readlink -f "$BAU/std/deflate.fi")
    rm "$BAU/std/deflate.fi"
    { sed '0,/^export {/s//export {\n    inflate_limited,/' "$src"; cat "$ROOT/kernel/user/certus/shims/deflate_limited.fi"; } > "$BAU/std/deflate.fi"
fi

cd "$BAU"
FIRNLIB="$BAU" "$FIRNC" -c -o "$BAU/certus.o" certus_main.fi
as --64 -o "$BAU/sysstub.o" "$ROOT/kernel/user/sysstub.s"
ld -T "$ROOT/kernel/user/user.ld" -o "$BAU/certus.dbg" \
    "$BAU/certus.o" "$BAU/sysstub.o"
mkdir -p "$(dirname "$ZIEL")"
cp "$BAU/certus.dbg" "$ZIEL"
[ -z "${CERTUS_DBG_OUT:-}" ] || cp "$BAU/certus.dbg" "$CERTUS_DBG_OUT"
strip --strip-all "$ZIEL"

echo "certus: $(stat -c%s "$ZIEL") Oktette -> $ZIEL"
