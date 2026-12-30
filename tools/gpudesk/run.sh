#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/gpudesk/run.sh -- the GPU compositor's composition (scene.fi, render.fi, compose.comp) on the host's Vulkan
# driver, with counter-proofs. Scan-out and dma-buf import need a device: coherency.fi and gpudesk.fi.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
if ! grep -q X_CMD_DISPATCH "$FIRN_TOOLCHAIN/lib/gpu/vk_mem.fi"; then
    echo "SKIP: Firn $FIRN_VERSION_USED has no Vulkan compute (FIRN_VERSION=0.1.6227 or newer)"
    exit 125
fi
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

oracle() { # oracle <source folder> -> exit code of the test, output in <folder>/log
    FIRNLIB= "$FIRNC0" "$1/oracle.fi" -o "$1/oracle" > "$1/log" 2>&1 || return 100
    timeout 60 "$1/oracle" >> "$1/log" 2>&1
}

mutant() { # mutant <name> <file> <sed expression>   the test must turn red
    mkdir "$D/$1" && cp tools/gpudesk/*.fi tools/gpudesk/compose.comp tools/gpudesk/compose.spv "$D/$1/"
    sed -i "$3" "$D/$1/$2"
    if cmp -s "$D/$1/$2" "tools/gpudesk/$2"; then
        bad "counter-proof $1: the mutation changed nothing"
        return
    fi
    if [ "$2" = compose.comp ]; then
        glslangValidator -V --target-env vulkan1.0 "$D/$1/$2" -o "$D/$1/compose.spv" > /dev/null || { bad "counter-proof $1: shader does not compile"; return; }
    fi
    oracle "$D/$1"
    [ $? = 1 ] && ok "counter-proof: $1 is noticed" || bad "counter-proof $1 passed or did not run"
}

mkdir "$D/real" && cp tools/gpudesk/*.fi tools/gpudesk/compose.spv "$D/real/"
oracle "$D/real"
code=$?
if grep -q '^SKIP' "$D/real/log"; then
    echo "SKIP: no Vulkan device on this host"
    exit 125
fi
sed 's/^/        /' "$D/real/log"
[ $code = 0 ] && ok "composition matches on the host driver" || bad "composition test (exit $code)"

glslangValidator -V --target-env vulkan1.0 tools/gpudesk/compose.comp -o "$D/fresh.spv" > /dev/null
cmp -s "$D/fresh.spv" tools/gpudesk/compose.spv && ok "compose.spv is built from compose.comp" || bad "compose.spv is stale"

mutant wrong-order scene.fi 's/order > l.order/order < l.order/'
mutant no-blending compose.comp 's/colour + below \* (1.0 - colour.a)/colour/'
mutant no-damage-tracking scene.fi 's/return content_damage(table, new)/return rect.none()/'

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = 0 ]
