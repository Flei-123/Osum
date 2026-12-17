#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate: foreign-app converter (.deb / AppImage -> local app package). Host only, runs in about a second.
# FA_REAL_DEB=<file.deb> additionally converts a real Debian package (e.g. galculator).
set -uo pipefail
cd "$(dirname "$0")/../.."
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok() { echo "  OK    $*"; pass=$((pass+1)); }
bad() { echo "  FAIL  $*"; fail=$((fail+1)); }
FA="python3 -I tools/foreignapps/foreignapp.py"

python3 -I tools/foreignapps/test_foreignapps.py > "$T/unit.txt" 2>&1 && ok "unit tests: $(tail -3 "$T/unit.txt" | head -1)" || { bad "unit tests"; tail -20 "$T/unit.txt"; }

python3 -W ignore -I tools/foreignapps/runtime/test_runtime.py > "$T/rt.txt" 2>&1 && ok "runtime builder tests: $(tail -3 "$T/rt.txt" | head -1)" || { bad "runtime builder tests"; tail -20 "$T/rt.txt"; }

# Counter-proof: with an empty runtime registry the same deb must be blocked (proves the dependency check is real).
python3 -I - > "$T/mut.txt" 2>&1 <<PY && ok "mutant: empty runtime registry blocks the deb" || { bad "mutant: dependency check does not bite"; cat "$T/mut.txt"; }
import os, sys, tempfile
sys.path.insert(0, "tools/foreignapps")
import fa_plan, fixtures
d = tempfile.mkdtemp(); deb = fixtures.make_deb(os.path.join(d, "m.deb"))
os.makedirs(os.path.join(d, "s"))
plan = fa_plan.inspect(deb, os.path.join(d, "s"), runtimes={})
sys.exit(0 if (not plan["ok"] and any("libc6" in b for b in plan["blocked"])) else 1)
PY

if [ -n "${FA_REAL_DEB:-}" ] && [ -f "$FA_REAL_DEB" ]; then
    echo stub > "$T/launcher"
    $FA convert "$FA_REAL_DEB" --out "$T/real" --launcher "$T/launcher" > "$T/real.txt" 2>&1 && ok "real deb converts: $(grep -m1 '"name"' "$T/real.txt" | tr -d ' ,')" || { bad "real deb"; tail -8 "$T/real.txt"; }
else
    echo "  SKIP  FA_REAL_DEB not set"
fi
echo "FOREIGNAPPS: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
