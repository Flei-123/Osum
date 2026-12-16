#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate `symbols`: the ratchet on the real tree plus counter-probes.
set -uo pipefail
cd "$(dirname "$0")/../.."
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
pass=0
fail=0
ok() { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
C=tools/symbols/count.sh

bash $C >"$D/out" 2>&1 && ok "tree: no new symbol path, $(head -1 "$D/out")" || bad "tree: $(tail -3 "$D/out")"

mkdir -p "$D/wl/kernel/user/netsym" "$D/wl/lib"
cp kernel/user/netsym/wlanglyph.fi "$D/wl/kernel/user/netsym/wlanglyph.fi" 2>/dev/null \
    || printf 'fn paint(disc: fn(u64, u64, u64, u64)) {}\n' > "$D/wl/kernel/user/netsym/wlanglyph.fi"
bash $C --root "$D/wl" --strict >/dev/null 2>&1 && bad "wlanglyph.fi not caught" || ok "wlanglyph.fi caught (strict)"

mkdir -p "$D/deep/kernel/user/a/b/paint" "$D/deep/lib"
printf 'fn f() {\n    uidraw.disc16(1, 2, 3, 4)\n}\n' > "$D/deep/kernel/user/a/b/paint/newglyph.fi"
bash $C --root "$D/deep" >/dev/null 2>&1 && bad "new disc16 path in a deep subfolder not caught" || ok "new disc16 path in a deep subfolder caught"

mkdir -p "$D/svg/kernel/user/x" "$D/svg/lib"
printf 'import svg.svgdoc\n' > "$D/svg/kernel/user/x/batpic.fi"
bash $C --root "$D/svg" >/dev/null 2>&1 && bad "new svgdoc builder not caught" || ok "new svgdoc builder caught"

mkdir -p "$D/clean/kernel/user/x" "$D/clean/lib"
printf 'import fui.ds_symbol\n' > "$D/clean/kernel/user/x/tray.fi"
bash $C --root "$D/clean" >/dev/null 2>&1 && ok "fui.ds_symbol user passes" || bad "fui.ds_symbol user flagged"

echo "symbols: $pass ok, $fail fail"
[ $fail -eq 0 ]
