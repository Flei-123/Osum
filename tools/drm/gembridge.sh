#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate gembridge: shim GEM objects as views of generic-core buffer objects, on the host against a fake core.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/summary.sh; summary_begin GEMBRIDGE
. tools/lib/tmpdir.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"; trap 'rm -rf "$D"; summary_guard' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
. compat/linuxkpi/flags.sh
lkpi_flags compat/linuxkpi/shim
SRC=compat/linuxkpi/shim/src/drm_gem_bridge.c

build() { # <bridge source> <binary>
    "$LKPI_CC" "${LKPI_CFLAGS[@]}" -c "$1" -o "$D/bridge.o" && "$LKPI_CC" "${LKPI_CFLAGS[@]}" -c compat/linuxkpi/gembridge/hosttest.c -o "$D/host.o" &&
        "$LKPI_CC" -static -nostdlib -no-pie -o "$2" "$D/host.o" "$D/bridge.o"
}
# mutant <name> <old text> <new text>: one rule broken in a COPY of the bridge; the test must notice.
mutant() {
    python3 -I - "$SRC" "$D/m.c" "$2" "$3" <<'PY' || { bad "mutant $1: pattern not found, the gate is stale"; return; }
import sys
src, dst, old, new = sys.argv[1:5]
text = open(src).read()
if old not in text:
    sys.exit(1)
open(dst, "w").write(text.replace(old, new, 1))
PY
    build "$D/m.c" "$D/m.bin" > "$D/m.build" 2>&1 || { bad "mutant $1: does not build"; head -3 "$D/m.build"; return; }
    "$D/m.bin" > "$D/m.out" 2>&1 && bad "mutant $1: the test still passes" || ok "counter-proof: mutant '$1' is caught ($(grep -c FAIL "$D/m.out") failing checks)"
}

if build "$SRC" "$D/gem.bin" > "$D/build.txt" 2>&1; then ok "bridge and host test build with the shim headers"; else bad "build"; head -8 "$D/build.txt"; summary_emit "$pass" "$fail"; exit $?; fi
"$D/gem.bin" > "$D/run.txt" 2>&1; rc=$?
grep -q ' FAIL' "$D/run.txt" && grep ' FAIL' "$D/run.txt"
[ $rc -eq 0 ] && ok "$(tail -1 "$D/run.txt")" || bad "host test: $(tail -1 "$D/run.txt")"
[ "$(grep -c ' ok$' "$D/run.txt")" -ge 21 ] && ok "all 21 checks ran" || bad "fewer checks ran than expected"

mutant "leak: last put forgets the core handle" 'if (obj->dev->ops->gem_close(obj->dev->core, obj->client, obj->handle))' 'if (!obj->dev->ops)'
mutant "early free at the second last put" 'if (--obj->refs)' 'if (--obj->refs > 1)'
mutant "no placement validation" ' || (placement & ~LKPI_GEM_PLACE_KNOWN)' ''
mutant "second export creates a second dma-buf" 'if (obj->exported) {' 'if (0) {'
mutant "import does not find known objects" 'if (obj->id == id && obj->client == client)' 'if (0)'
mutant "import keeps the duplicate handle" 'if (handle != obj->handle)' 'if (0)'
mutant "unexport keeps the reference" 'obj->exported = false;
	lkpi_gem_put(obj);' 'obj->exported = false;'
summary_emit "$pass" "$fail" 10
