#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Calculator-engine benchmark: the same Firn source as an OrientOS ELF and as .wasm run by wasmhost (AOT, install-time
# cache) in ONE QEMU boot. Prints the median run times and the ratio wasm/native (target <= 1.05).
#   /root/jarvis/bin/heavy bash tools/wasmhost/bench/run.sh [runs]
set -uo pipefail
cd "$(dirname "$0")/../../.."
ROOT=$(pwd)
RUNS=${1:-5}
. tools/lib/brand-env.sh
. tools/lib/firnenv.sh
. tools/lib/qemu.sh
export FIRNLIB="${FIRNLIB:-$ROOT/lib}"
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT

fail() { echo "BENCH FAIL: $1" >&2; exit 1; }

# 1. native ELF: scratch copy of kernel/user (symlinks) so the bench never lands in the shipped tree
cp -rs "$ROOT/kernel/user" "$D/user"
for f in calcengine calcbench_native; do rm -f "$D/user/$f.fi"; cp "tools/wasmhost/bench/$f.fi" "$D/user/$f.fi"; done
mkdir -p "$D/bin"
USRC="$D/user" bash tools/sync/build.sh "$D/bin" 0 calcbench_native sh echo ls cat > "$D/prog.log" 2>&1 \
    || { tail -15 "$D/prog.log"; fail "native build"; }

# 2. wasm: same engine source, release-safe like the shipped web demos
mkdir -p "$D/w"
cp tools/wasmhost/bench/calcengine.fi tools/wasmhost/bench/calcbench_wasm.fi "$D/w/"
(cd "$D/w" && "$FIRNC" --opt-level=release-safe --target=wasm32-browser -o "$D/calcbench.wasm" calcbench_wasm.fi) \
    > "$D/wasm.log" 2>&1 || { tail -15 "$D/wasm.log"; fail "wasm build"; }

bash kernel/user/wasmhost/build.sh "$D/wasmhost.elf" > "$D/wh.log" 2>&1 || { tail -15 "$D/wh.log"; fail "wasmhost build"; }
./tools/build-kernel.sh "$D/k.img" --stufe 0 > "$D/k.log" 2>&1 || { tail -10 "$D/k.log"; fail "kernel build"; }

cat > "$D/bench.info" <<'EOT'
manifest=2
id=com.fleitec.calcbench
name=CalcBench
version=1.0.0
kind=app
outputs=web
web.memory=16
web.fuel=900000000000
EOT
{
    echo "echo ==PRECOMPILE=="
    echo "/bin/wasmhost /t/calcbench.wasm --precompile --cache-dir=/tmp/aot"
    for i in $(seq "$RUNS"); do
        echo "echo ==NATIVE=="
        echo "/bin/calcbench_native"
        echo "echo ==WASM=="
        echo "/bin/wasmhost /t/calcbench.wasm --headless --cache-dir=/tmp/aot --manifest=/t/bench.info"
    done
    echo "echo ==DONE=="
} > "$D/test.sh"

# --v3 like the shipped image: OFS v2 cuts file names at 23 octets, shorter than an AOT cache entry name.
bash tools/mkfsfi/mkfs.sh build "$D/disk.img" 32000 --v3 /bin/ /lib/ /t/ /tmp/ /proc/ /dev/ /var/ \
    /bin/sh="$D/bin/sh.elf" /bin/echo="$D/bin/echo.elf" /bin/ls="$D/bin/ls.elf" /bin/cat="$D/bin/cat.elf" \
    /bin/calcbench_native="$D/bin/calcbench_native.elf" /bin/wasmhost="$D/wasmhost.elf" \
    /t/calcbench.wasm="$D/calcbench.wasm" /t/bench.info="$D/bench.info" /t/test.sh="$D/test.sh" \
    > "$D/mkfs.log" 2>&1 || { tail -5 "$D/mkfs.log"; fail "disk image"; }

CPU_ARG="-cpu max"; [ "${OSUM_QEMU_ACCEL:-}" = kvm ] && CPU_ARG="-cpu host"
timeout 900 $QEMU_X86 $CPU_ARG -smp 2 -kernel "$D/k.img" -m 1024 \
    -append "osum vfs script=sh /t/test.sh;exit" -serial "file:$D/ser.txt" -display none -no-reboot \
    -drive "file=$D/disk.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
tr -cd '\11\12\15\40-\176' < "$D/ser.txt" > "$D/clean.txt"
grep -a "==DONE==" "$D/clean.txt" > /dev/null || { tail -20 "$D/clean.txt"; fail "guest did not finish"; }

python3 - "$D/clean.txt" <<'PYEOF'
import re, statistics, sys
text = open(sys.argv[1], errors="replace").read()
native = [int(m) for m in re.findall(r"CALC-NATIVE checksum=\d+ ms=(\d+)", text)]
wasm = [int(m) for m in re.findall(r"wasmhost: start_ms=(\d+)", text)]
sums = set(re.findall(r"CALC-(?:NATIVE|WASM) checksum=(\d+)", text))
print("native ms:", native)
print("wasm   ms:", wasm)
if not native or len(native) != len(wasm):
    sys.exit("BENCH FAIL: missing samples")
if len(sums) != 1:
    sys.exit("BENCH FAIL: checksums differ: %s" % sorted(sums))
nm, wm = statistics.median(native), statistics.median(wasm)
print("checksum (identical in both builds):", sums.pop())
print("median native %d ms, wasm %d ms, ratio wasm/native = %.3f" % (nm, wm, wm / max(nm, 1)))
PYEOF
