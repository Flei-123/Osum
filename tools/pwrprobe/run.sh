#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate pwrprobe: the probe module builds as a signed package, links only against the
# module API (no osum_panic), and report.py turns real klog lines into the expected watts.
set -uo pipefail
cd "$(dirname "$0")/../.."
pass=0
fail=0
ok() { echo "  ok   $1"; pass=$((pass + 1)); }
bad() { echo "  FAIL $1"; fail=$((fail + 1)); }

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export OSUM_MODULE_SEED=$(python3 tools/module/signkey.py seed dev)
TSC_HZ=1996604000

echo "== 1. package builds and links only the module API =="
if bash tools/pwrprobe/build.sh "$scratch/pkg" > "$scratch/build.txt" 2>&1; then ok "package builds, signature checks"; else bad "build: $(tail -3 "$scratch/build.txt")"; fi
if grep -qx 'undefined symbols: k_abi k_puts ' "$scratch/build.txt"; then ok "undefined symbols are exactly k_abi k_puts"; else bad "symbols: $(grep undefined "$scratch/build.txt")"; fi

echo "== 2. a checked add pulls in osum_panic (counter-proof for the symbol check) =="
mkdir -p "$scratch/mut"
sed 's/line_len = line_len +% 1/line_len = line_len + 1/' module/store/pwrprobe.fi > "$scratch/mut/pwrprobe.fi"
bash tools/module/build.sh "$scratch/mut.omod" --source "$scratch/mut/pwrprobe.fi" --name pwrprobe --abi 1 > "$scratch/mut.txt" 2>&1
if grep -q 'osum_panic' "$scratch/mut.txt"; then ok "mutant with a checked add is caught"; else bad "mutant not caught: $(grep undefined "$scratch/mut.txt")"; fi

echo "== 3. report.py on real klog lines =="
out=$(python3 -I tools/pwrprobe/report.py tools/pwrprobe/sample-klog.txt --tsc-hz $TSC_HZ 2>&1)
for needle in "interval 107 s: package 6.52 W" "busy spin 3.0 s on one core: package 14.65 W" "d0=2000 MHz, d1=1800 MHz, d2=1600 MHz" "CC6 enable bits [1, 1, 1]"; do
    if echo "$out" | grep -qF "$needle"; then ok "report: $needle"; else bad "report lacks '$needle'"; fi
done

echo "== 4. the 32-bit energy counter wrap is handled =="
cat > "$scratch/wrap.txt" <<'EOS'
[1] 0/5 I mod: pwrprobe S tsc=0000000077359400 pkg=00000000fffe0000 core=0000000000000000
[2] 0/5 I mod: pwrprobe S tsc=00000000ee6b2800 pkg=0000000000020000 core=0000000000000000
EOS
out=$(python3 -I tools/pwrprobe/report.py "$scratch/wrap.txt" --tsc-hz 2000000000 2>&1)
if echo "$out" | grep -qF "interval 1 s: package 4.00 W"; then ok "wrap: 4 W over 1 s"; else bad "wrap not handled: $out"; fi

echo "PWRPROBE: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
