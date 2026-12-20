#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/battest/run.sh -- battery time estimate: ONE calculation (lib/power/battest.fi), event-fed from every source.
#   bash tools/battest/run.sh   (BATTEST_HOST_ONLY=1 skips the kernel-profile compile of the feeders)
# 1) host test of the estimator (smoothing, CV taper, unsure-after-change)  2) kernel-profile compile of the estimator
# 3) structure: nobody else computes a battery time (static ratchet), every source feeds the estimator, SAM/ACPI changes
#    raise the change event  4) negative control: the old linear formula in a doctored copy must turn the gate red.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); echo "  OK    $1"; }
bad() { fail=$((fail+1)); echo "  FAIL  $1"; }

host_test() {
    local src=$1
    FIRNLIB="$PWD/lib" $FIRNC --profile=app "$src" -o "$T/host" > "$T/host.build" 2>&1 || { echo "build failed"; grep -v '^warning' "$T/host.build" | head -10; return 2; }
    "$T/host" > "$T/host.out"; local rc=$?
    grep '^FAIL' "$T/host.out" | head -10
    tail -1 "$T/host.out"
    return $rc
}

echo "== 1. host test =="
out=$(host_test tools/battest/host.fi); rc=$?
[ "$rc" = 0 ] && ok "host.fi: $(echo "$out" | tail -1)" || { bad "host.fi: $out"; }
n=$(grep -c '^ok' "$T/host.out" 2>/dev/null || echo 0)
[ "$n" -ge 14 ] && ok "at least 14 checks ran ($n)" || bad "only $n checks ran"

echo "== 2. kernel-profile compile =="
printf 'profile kernel\nimport power.battest\nexport { probe }\nfn probe(e: u64) -> u64 {\n    battest.feed(e as *mut battest.Est, 1, 1, 1, 1, 1)\n    return battest.minutes(e as *mut battest.Est)\n}\n' > "$T/k.fi"
FIRNLIB="$PWD/lib" $FIRNC --profile=kernel -c "$T/k.fi" -o "$T/k.o" > "$T/k.err" 2>&1 \
    && ok "lib/power/battest.fi compiles in profile kernel" || { bad "battest does not compile in profile kernel"; grep -v '^warning' "$T/k.err" | head; }

echo "== 3. structure =="
python3 -I tools/battest/check.py . > "$T/check.out"; crc=$?
cat "$T/check.out"
[ "$crc" = 0 ] && ok "structure check clean" || bad "structure check found problems"

echo "== 4. negative controls =="
# (a) the old linear estimator inside the library: the host test must go red
mkdir -p "$T/neg"
cp -r lib "$T/neg/"
python3 -I - "$T/neg/lib/power/battest.fi" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
s = s.replace("(*e).ema = (*e).ema + ((rate - (*e).ema) * dt) / (EMA_TAU_MS + dt)", "(*e).ema = rate")
s = s.replace("(*e).ema = (*e).ema - (((*e).ema - rate) * dt) / (EMA_TAU_MS + dt)", "(*e).ema = rate")
s = s.replace("return cc_part + cv_minutes(full - knee, peak, peak)", "return ((full - rem) * MINUTES_PER_HOUR) / (*e).ema")
s = s.replace("        return cv_minutes(full - rem, (*e).ema, peak)", "        return ((full - rem) * MINUTES_PER_HOUR) / (*e).ema")
open(p, "w").write(s)
PY
FIRNLIB="$T/neg/lib" $FIRNC --profile=app tools/battest/host.fi -o "$T/neg/host" > "$T/neg.build" 2>&1 && "$T/neg/host" > "$T/neg.out"
nf=$(grep -c '^FAIL' "$T/neg.out" 2>/dev/null); nf=${nf:-0}
[ "$nf" -ge 3 ] && ok "linear estimator in the library turns the host test red ($nf checks)" || bad "doctored estimator not caught ($nf red)"
# (b) a second calculator and a source that stops feeding: the structure check must go red
mkdir -p "$T/neg2"
for f in kernel/pwr/batt.fi kernel/pwr/pmon.fi kernel/acpi/acpiev.fi kernel/drv/hid/sam/sambat.fi kernel/drv/hid/sam/sam.fi; do
    mkdir -p "$T/neg2/$(dirname "$f")"; cp "$f" "$T/neg2/$f"
done
printf 'fn old_minutes(amount: u64, rate: u64) -> u64 {\n    return (amount * 60) / rate\n}\n' >> "$T/neg2/kernel/pwr/batt.fi"
sed -i 's/batt.feed_estimate(state, zust/batt.skip_estimate(state, zust/' "$T/neg2/kernel/acpi/acpiev.fi"
python3 -I tools/battest/check.py "$T/neg2" > "$T/neg2.out"
grep -q 'hand-rolled battery time' "$T/neg2.out" && ok "second calculator caught" || bad "second calculator not caught"
grep -q 'ACPI _BST read feeds' "$T/neg2.out" && ok "ACPI source that stops feeding caught" || bad "missing feeder not caught"

echo "BATTEST: $pass passed, $fail failed"
[ "$fail" = 0 ]
