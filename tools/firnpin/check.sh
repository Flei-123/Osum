#!/usr/bin/env bash
set -uo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
. "$ROOT/tools/lib/summary.sh"
. "$ROOT/tools/lib/firnenv.sh"
summary_begin FIRNPIN
trap summary_guard EXIT
SHADOWS="$ROOT/tools/firnpin/shadows.txt"
pass=0
fail=0
ok() { echo "  OK    $*"; pass=$((pass + 1)); }
bad() { echo "  FAIL  $*"; fail=$((fail + 1)); }

[ -f "$ROOT/firn.toolchain" ] && ok "firn.toolchain present" || bad "firn.toolchain missing"
[ -d "$FIRN_TOOLCHAIN/lib" ] && ok "toolchain $FIRN_VERSION_USED installed" || bad "toolchain $FIRN_VERSION_USED not installed"

for path in vendor/firn/bin vendor/firn/lib vendor/firn/COMMIT vendor/firn/fetch-firnc.sh; do
    [ -e "$ROOT/$path" ] && bad "forbidden path exists: $path" || ok "absent: $path"
done

refs=$(git -C "$ROOT" grep -lI 'vendor/firn' -- . ':!*.md' ':!reports' ':!belege' ':!.mess' ':!tools/lib/firnenv.sh' ':!tools/firnpin/check.sh' || true)
[ -z "$refs" ] && ok "no script refers to vendor/firn" || bad "vendor/firn referenced in: $(echo $refs | tr '\n' ' ')"

# A font face has to fit the slot the text renderers reserve for it, or text goes missing without failing any build.
slot=$(sed -n 's/^const FONT_WORDS: u64 = \([0-9]*\)$/\1/p' "$ROOT/lib/fontslot.fi")
probe=$(mktemp -d)
cat > "$probe/size.fi" <<'PROBE'
import font.ttf
import font.metrics
fn main() -> i32 {
    var f: [ttf.Font; 2] = [ttf.font_new(); 2]
    var s: [metrics.FontSet; 2] = [metrics.fontset_new(); 2]
    unsafe {
        let face: u64 = (&f[1]) as u64 - (&f[0]) as u64
        let set: u64 = (&s[1]) as u64 - (&s[0]) as u64
        if set > face {
            println(f"{set}")
        } else {
            println(f"{face}")
        }
    }
    return 0
}
PROBE
face=$(cd "$probe" && env -u FIRNLIB "$FIRN_TOOLCHAIN/bin/firnc" size.fi -o size > /dev/null 2>&1 && ./size)
rm -rf "$probe"
if [ -n "$face" ] && [ -n "$slot" ] && [ "$face" -le $((slot * 8)) ]; then
    ok "largest font struct ($face bytes) fits the slot ($((slot * 8)) bytes)"
else
    bad "largest font struct (${face:-unmeasured} bytes) does not fit lib/fontslot.fi (${slot:-unreadable} words)"
fi

while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    [ -f "$ROOT/lib/$rel" ] || { bad "stale shadow entry: $rel"; continue; }
    [ -f "$FIRN_TOOLCHAIN/lib/$rel" ] || { bad "shadow entry not in toolchain: $rel"; continue; }
    if cmp -s "$ROOT/lib/$rel" "$FIRN_TOOLCHAIN/lib/$rel"; then
        bad "duplicate (identical to toolchain), delete it: $rel"
    else
        ok "shadow $rel"
    fi
done < "$SHADOWS"

while IFS= read -r rel; do
    [ -f "$FIRN_TOOLCHAIN/lib/$rel" ] || continue
    grep -qxF "$rel" "$SHADOWS" && continue
    if cmp -s "$ROOT/lib/$rel" "$FIRN_TOOLCHAIN/lib/$rel"; then
        bad "duplicate (identical to toolchain), delete it: $rel"
    else
        bad "unlisted shadow of toolchain lib: $rel"
    fi
done < <(git -C "$ROOT" ls-files lib | grep '\.fi$' | sed 's#^lib/##')

# The kernel build does not cover the boot loaders, so a pin bump can break them unnoticed.
LOADERS=$(mktemp -d)
bash "$ROOT/tools/bootloader/build.sh" "$LOADERS/uefi.efi" > "$LOADERS/uefi.txt" 2>&1 \
    && ok "UEFI boot loader builds" || { tail -8 "$LOADERS/uefi.txt"; bad "UEFI boot loader does not build"; }
bash "$ROOT/tools/bootloader/build-bios.sh" "$LOADERS/bios" > "$LOADERS/bios.txt" 2>&1 \
    && ok "BIOS boot loader builds" || { tail -8 "$LOADERS/bios.txt"; bad "BIOS boot loader does not build"; }
rm -rf "$LOADERS"

# Nor the loadable modules: a pin bump once stopped every module source from building. amd* go through amdprobe's build,
# which also assembles the per-action sources of amdpwr.
MODS=$(mktemp -d)
export FIRNLIB="$ROOT/lib"
LIBDIRS=(--libdir lib/thc --libdir lib/ipts --libdir module/store/thcmod --libdir module/store/testlib)
DEV_SEED=$(python3 "$ROOT/tools/module/signkey.py" seed dev)
broken=""
cd "$ROOT"
for src in module/*.fi module/store/*.fi; do
    case $src in module/store/amd*) continue ;; esac
    OSUM_MODULE_SEED=$DEV_SEED bash tools/module/build.sh "$MODS/m.omod" --source "$src" "${LIBDIRS[@]}" > "$MODS/log" 2>&1 \
        || { tail -3 "$MODS/log"; broken="$broken $src"; }
done
OSUM_MODULE_SEED=$DEV_SEED bash tools/amdprobe/build.sh "$MODS/amd" > "$MODS/log" 2>&1 \
    || { tail -3 "$MODS/log"; broken="$broken tools/amdprobe/build.sh"; }
[ -z "$broken" ] && ok "every loadable module builds" || bad "modules do not build:$broken"
rm -rf "$MODS"

summary_emit "$pass" "$fail" 12
