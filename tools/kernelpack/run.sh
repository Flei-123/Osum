#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# The product kernel is one compressed file that unpacks itself: two of them fit the 34 MiB boot partition of installed
# devices, it boots like the plain image, and a damaged file stops with a message instead of running garbage.
set -uo pipefail
cd "$(dirname "$0")/../.."
LIMIT=$((12 * 1024 * 1024))
WORDS="osum nokbd nosched noproc nofs noring3"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { pass=$((pass + 1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$1"; }
KVM=(); [ -w /dev/kvm ] && KVM=(-accel kvm -cpu host)

boot() { # kernel log
    timeout "${BOOT_TIMEOUT:-120}" qemu-system-x86_64 "${KVM[@]}" -kernel "$1" -m 1024 -append "$WORDS" \
        -serial "file:$2" -display none -no-reboot -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
}

memory_map() { # image -- merged [start, end) of all load segments
    readelf -lW "$1" | awk '$1 == "LOAD" {print $4, $6}' | python3 -I -c '
import sys
PAGE = 4096
spans = sorted((int(a, 16), (int(a, 16) + int(n, 16) + PAGE - 1) // PAGE * PAGE) for a, n in map(str.split, sys.stdin))
print(hex(spans[0][0]), hex(max(end for _, end in spans)))'
}

echo "== 1. build =="
if bash tools/build-kernel.sh "$T/packed.mb" --product > "$T/build.txt" 2>&1; then ok "product kernel"; else
    tail -5 "$T/build.txt"; bad "product kernel"; echo "KERNELPACK: $pass passed, $fail failed"; exit 1; fi
objcopy -O elf32-i386 --strip-all "$T/packed.mb.elf" "$T/plain.mb"
SIZE=$(stat -c %s "$T/packed.mb")
[ "$SIZE" -le "$LIMIT" ] && ok "file is $SIZE bytes (limit $LIMIT)" || bad "file is $SIZE bytes, limit $LIMIT"
PLAIN=$(stat -c %s "$T/plain.mb")
[ "$PLAIN" -gt "$LIMIT" ] && ok "counter-proof: the plain image ($PLAIN bytes) breaks the limit" \
    || bad "counter-proof: the plain image ($PLAIN bytes) is below the limit too"
grep -aqE 'osum [0-9a-f]{7}[+0-9a-f]' "$T/packed.mb" && ok "the commit is readable in the file" || bad "no commit in the file"
MAP=$(memory_map "$T/packed.mb")
[ "$MAP" = "$(memory_map "$T/plain.mb")" ] && ok "a loader reserves the same memory as for the plain image ($MAP)" \
    || bad "memory map $MAP, plain image $(memory_map "$T/plain.mb")"

echo "== 2. boot =="
boot "$T/packed.mb" "$T/packed.txt"
grep -aq 'kernel: done' "$T/packed.txt" && ok "the packed kernel boots" || bad "the packed kernel does not boot"

echo "== 3. counter-proof: the recorded length does not match =="
python3 -I - "$T/packed.mb" "$T/damaged.mb" <<'E2'
import sys

data = bytearray(open(sys.argv[1], "rb").read())
data[-4] ^= 0xFF        # gzip ends with the unpacked length
open(sys.argv[2], "wb").write(data)
E2
BOOT_TIMEOUT=15 boot "$T/damaged.mb" "$T/damaged.txt"
grep -aq 'osum: kernel image damaged' "$T/damaged.txt" && ok "a damaged file says so" || bad "no message for a damaged file"
grep -aq 'kernel: done' "$T/damaged.txt" && bad "a damaged file still boots" || ok "a damaged file does not start"

echo "KERNELPACK: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
