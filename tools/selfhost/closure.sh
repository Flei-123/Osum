#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
entry=$1
entrydir=$(cd "$(dirname "$entry")" && pwd)
. "$root/tools/lib/firnenv.sh"
declare -A seen
walk() {
    local file=$1 mod rel found cand
    [[ -n ${seen[$file]:-} ]] && return
    seen[$file]=1
    printf '%s\n' "$file"
    # Embedded data files are compile inputs too; without them the guest and the staged host tree cannot compile.
    while read -r rel; do
        printf '%s\n' "$(dirname "$file")/$rel"
    done < <(sed -n 's/^[^/]*__include_str("\([^"]*\)").*/\1/p' "$file")
    while read -r mod; do
        rel=${mod//./\/}.fi
        found=""
        # Like firnc: folder modules import from the program root, not from their own folder.
        for cand in "$entrydir/$rel" "$(dirname "$file")/$rel" "$root/lib/$rel" "$FIRN_TOOLCHAIN/lib/$rel"; do
            if [[ -f $cand ]]; then found=$cand; break; fi
        done
        [[ -n $found ]] || { echo "closure: unresolved import $mod in $file" >&2; exit 1; }
        walk "$found"
    done < <(sed -n 's/^import[[:space:]]\+\([A-Za-z0-9_.]\+\).*/\1/p' "$file")
}
walk "$entrydir/$(basename "$entry")"
# The compiler imports these on its own when a source uses them: the list firnc1 carries (IMPLICIT_NAMES)
# and the ones its prelude adds.
implicit=$(sed -n 's/^static IMPLICIT_NAMES: \[u8; [0-9]*\] = "\([^"]*\)".*/\1/p' "$FIRN_TOOLCHAIN/src/firnc1.fi")
[[ -n $implicit ]] || { echo "closure: IMPLICIT_NAMES not found in the toolchain" >&2; exit 1; }
implicit=${implicit%%\\0*}
for mod in ${implicit//|/ } io format derive; do
    walk "$FIRN_TOOLCHAIN/lib/std/$mod.fi"
done
