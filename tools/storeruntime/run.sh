#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
rc=0

build_and_run() {
    local lib=$1 tag=$2
    FIRNLIB="$lib" "$FIRNC" --profile=app tools/storeruntime/host.fi -o "$T/host-$tag" > "$T/build-$tag.txt" 2>&1 \
        || { echo "FAIL  build $tag"; grep -v '^warning' "$T/build-$tag.txt" | head -20; return 2; }
    "$T/host-$tag" > "$T/out-$tag.txt"
    local prc=$?
    grep '^FAIL' "$T/out-$tag.txt" | head -20
    echo "$prc" > "$T/rc-$tag"
    return 0
}

FIRNLIB="$PWD/lib" "$FIRNC" --profile=kernel -c tools/storeruntime/kcheck.fi -o "$T/kcheck.o" > "$T/kcheck.build" 2>&1 \
    && echo "OK    store.runtime compiles in profile kernel" \
    || { echo "FAIL  store.runtime does not compile in profile kernel"; grep -v '^warning' "$T/kcheck.build" | head -20; rc=1; }

build_and_run "$PWD/lib" real || exit 1
checks=$(sed -n 's/^checks=\([0-9]*\) fails=.*/\1/p' "$T/out-real.txt")
fails=$(sed -n 's/^checks=.* fails=\([0-9]*\)/\1/p' "$T/out-real.txt")
[ "$(cat "$T/rc-real")" = 0 ] || rc=1

mutate() {
    local name=$1 expr=$2
    local lib="$T/lib-$name"
    mkdir -p "$lib"
    for e in lib/*; do [ "$(basename "$e")" = store ] || ln -s "$PWD/$e" "$lib/$(basename "$e")"; done
    mkdir -p "$lib/store"
    cp lib/store/*.fi "$lib/store/"
    sed "$expr" "lib/store/runtime.fi" > "$lib/store/runtime.fi"
    cmp -s "lib/store/runtime.fi" "$lib/store/runtime.fi" && { echo "FAIL  mutant $name changed nothing"; rc=1; return; }
    build_and_run "$lib" "$name" || { rc=1; return; }
    local mf
    mf=$(sed -n 's/^checks=.* fails=\([0-9]*\)/\1/p' "$T/out-$name.txt")
    if [ "${mf:-0}" -gt 0 ]; then echo "OK    old logic $name is caught ($mf red)"; else echo "FAIL  old logic $name stays green"; rc=1; fi
}

mutate no_wasm_word 's/return RT_WASM/return RT_NATIVE/'
mutate no_explicit 's/if explicit != RT_UNKNOWN {/if false {/'
mutate no_linux_name 's/if is_known_linux(short) {/if false {/'
mutate no_variant 's/if by_var != RT_UNKNOWN {/if false {/'

echo "STORERUNTIME: ${checks:-0} passed, ${fails:-0} failed"
exit "$rc"
