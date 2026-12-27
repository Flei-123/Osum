#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate amdprobe (host only): the iGPU probe and power modules build as signed packages, link only the
# module API, and run -- compiled for the host -- against a fake SMU that records every message.
set -uo pipefail
cd "$(dirname "$0")/../.."
pass=0
fail=0
ok() { echo "  ok   $1"; pass=$((pass + 1)); }
bad() { echo "  FAIL $1"; fail=$((fail + 1)); }

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export OSUM_MODULE_SEED=$(python3 tools/module/signkey.py seed dev)
. tools/lib/firnenv.sh
firnenv_need_firnc1 > /dev/null 2>&1
FIRNC=$FIRN_TOOLCHAIN/bin/firnc
LIB=module/store/amdlib
API_READ="k_abi k_clock_ns k_ioremap k_pcibar k_pcicfg_read k_puts"
ACTIONS=$(tail -n +2 tools/amdprobe/actions.tsv | cut -f1)

# host_bin <name> <main.fi> [act.fi]: compile the module for the host and link the fake-hardware harness.
host_bin() {
    local name=$1 main=$2 act=${3:-} dir="$scratch/src/$1"
    mkdir -p "$dir/amdlib" "$scratch/bin"
    cp "$LIB"/*.fi "$dir/amdlib/"
    cp "$main" "$dir/$(basename "$main")"
    [ -n "$act" ] && cp "$act" "$dir/act.fi"
    "$FIRNC" -o "$scratch/$name.o" "$dir/$(basename "$main")" > "$scratch/$name.log" 2>&1 || { cat "$scratch/$name.log"; return 1; }
    gcc -O1 -no-pie -Wall -Wl,-z,noexecstack -o "$scratch/bin/$name" tools/amdprobe/hosttest/*.c "$scratch/$name.o" > "$scratch/$name.gcc" 2>&1 \
        || { cat "$scratch/$name.gcc"; return 1; }
}

echo "== 1. packages build, are signed, and link only the module API =="
if bash tools/amdprobe/build.sh "$scratch/pkg" > "$scratch/build.txt" 2>&1; then ok "all packages build and pass mkpkg check"; else bad "build: $(tail -3 "$scratch/build.txt")"; fi
for pkg in amdprobe $(for a in $ACTIONS; do echo "amdpwr-$a"; done); do
    if grep -qx "$pkg: undefined symbols: $API_READ " "$scratch/build.txt"; then ok "$pkg: undefined symbols are exactly the module API"; else bad "$pkg symbols: $(grep "^$pkg:" "$scratch/build.txt")"; fi
done
if grep -qx "amdpci: undefined symbols: k_abi k_pcibar k_pcicfg_read k_puts " "$scratch/build.txt"; then ok "amdpci: no mmio, no clock"; else bad "amdpci symbols: $(grep '^amdpci:' "$scratch/build.txt")"; fi

echo "== 2. rights and match lines =="
inf() { cat "$scratch/pkg/$1/driver.inf"; }
if inf amdpci | grep -qx 'rights=pci-cfg' && ! inf amdpci | grep -q mmio; then ok "amdpci has only pci-cfg (the kernel does not force D0 on its devices)"; else bad "amdpci rights"; fi
if inf amdpci | grep -q 'match=pci 1002:15e7'; then bad "amdpci must not match the iGPU (it would compete with amdprobe)"; else ok "amdpci does not match the iGPU"; fi
for m in 'pci 1002:1637' 'pci 1022:15e2' 'pci 1022:15df'; do
    if inf amdpci | grep -qx "match=$m"; then ok "amdpci matches $m"; else bad "amdpci lacks match $m"; fi
done
for pkg in amdprobe $(for a in $ACTIONS; do echo "amdpwr-$a"; done); do
    if inf "$pkg" | grep -qx 'rights=pci-cfg,mmio' && [ "$(inf "$pkg" | grep -c '^match=')" = 1 ] && inf "$pkg" | grep -qx 'match=pci 1002:15e7'; then ok "$pkg: pci-cfg,mmio, one match = the iGPU"; else bad "$pkg inf: $(inf "$pkg" | tr '\n' ' ')"; fi
done
for a in $ACTIONS; do
    [ -f "module/store/amdpwr/$(grep -P "^$a\t" tools/amdprobe/actions.tsv | cut -f2)" ] && ok "action $a has its source file" || bad "action $a: source file missing"
done

echo "== 3. read-only proof: the probe contains no write-module code =="
host_bin amdprobe module/store/amdprobe.fi || bad "amdprobe does not compile for the host"
host_bin amdpci module/store/amdpci.fi || bad "amdpci does not compile for the host"
for a in $ACTIONS; do
    f=$(grep -P "^$a\t" tools/amdprobe/actions.tsv | cut -f2)
    host_bin "amdpwr-$a" module/store/amdpwr/main.fi "module/store/amdpwr/$f" || bad "amdpwr-$a does not compile for the host"
done
if [ "$(readelf -sW "$scratch/amdprobe.o" | grep -c 'smucmd')" = 0 ] && ! grep -q 'smucmd' module/store/amdprobe.fi; then ok "amdprobe has no smucmd symbol and never imports it"; else bad "amdprobe contains write-module code"; fi
mkdir -p "$scratch/mut/amdlib"
cp "$LIB"/*.fi "$scratch/mut/amdlib/"
sed 's/^import amdlib.smuquery$/import amdlib.smuquery\nimport amdlib.smucmd/; s/^    ask(prefix, smuregs.M_TEST, TEST_ARG)$/    ask(prefix, smuregs.M_TEST, TEST_ARG)\n    smucmd.step(smuregs.M_POWER_DOWN_VCN, 0)/' module/store/amdprobe.fi > "$scratch/mut/amdprobe.fi"
"$FIRNC" -o "$scratch/mut.o" "$scratch/mut/amdprobe.fi" > "$scratch/mut.log" 2>&1
if [ "$(readelf -sW "$scratch/mut.o" | grep -c 'smucmd')" -gt 0 ]; then ok "mutant probe that calls smucmd.step is caught by the symbol check"; else bad "mutant not caught: $(tail -2 "$scratch/mut.log")"; fi

echo "== 4. a checked add pulls in osum_panic (counter-proof for the symbol check) =="
mkdir -p "$scratch/mut2/amdlib"
cp "$LIB"/*.fi "$scratch/mut2/amdlib/"
sed -i 's/line_len = line_len +% 1/line_len = line_len + 1/' "$scratch/mut2/amdlib/kline.fi"
cp module/store/amdprobe.fi "$scratch/mut2/amdprobe.fi"
"$FIRNC" -o "$scratch/mut2.o" "$scratch/mut2/amdprobe.fi" > "$scratch/mut2.log" 2>&1
if readelf -sW "$scratch/mut2.o" | grep 'osum_panic' >/dev/null; then ok "mutant with a checked add links osum_panic"; else bad "checked-add mutant not caught"; fi

echo "== 5. modules against the fake SMU =="
python3 -I tools/amdprobe/hosttest/scenarios.py "$scratch/bin" > "$scratch/scen.txt" 2>&1
cat "$scratch/scen.txt"
sp=$(grep -c '^  ok ' "$scratch/scen.txt")
sf=$(grep -c '^  FAIL ' "$scratch/scen.txt")
pass=$((pass + sp))
fail=$((fail + sf))

echo "== 6. report.py on synthetic klog lines =="
out=$(python3 -I tools/amdprobe/report.py tools/amdprobe/sample-klog-synthetic.txt 2>&1)
for needle in "SMU firmware 0.55.84.0" "interface version 14" "GFXCLK 2000 MHz (limits 400..2000 MHz)" "GFXOFF status 2 (not in GFXOFF)" "15e7: D-state D0" "mailbox layout plausible" "GFXCLK is at its maximum at idle"; do
    if echo "$out" | grep -qF "$needle"; then ok "report: $needle"; else bad "report lacks '$needle'"; fi
done

echo "AMDPROBE: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
