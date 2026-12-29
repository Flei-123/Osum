#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Cold-start gate: paging a mapped file in from NVMe must take few, large commands and read little more than the file.
# Counts commands and sectors (not time), so host load cannot turn it red or green.
# Env: KERNEL=<image> (skips the kernel build, for counter-checks against an older kernel).
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
finish() { echo "FAULTREAD: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit $?; }
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
: "${OSUM_QEMU_ACCEL:=tcg}"
[ -e /dev/kvm ] && [ "$OSUM_QEMU_ACCEL" = tcg ] && OSUM_QEMU_ACCEL=kvm
. tools/lib/firnenv.sh

FILE_MIB=8
# One cluster is 16 pages: one data command plus its two pointer blocks. A 4 KiB-per-command kernel needs 16 for the data alone.
CLUSTERS=$((FILE_MIB * 16))
MAX_COMMANDS=$((CLUSTERS * 7 / 2))
# Pointer blocks inside the span cost a few percent; anything above this is read-ahead that is thrown away.
MAX_SECTORS=$((FILE_MIB * 2048 * 13 / 10))

echo "== 1. build =="
PROGS="sh echo"
mkdir -p "$D/bin"
bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/b.txt" 2>&1 || { bad "programs"; head -10 "$D/b.txt"; finish; }
musl-gcc -static -Os -o "$D/bin/touch.elf" tools/faultread/touch.c || { bad "touch.c"; finish; }
K=${KERNEL:-$D/k.img}
if [ -z "${KERNEL:-}" ]; then
    ./tools/build-kernel.sh "$K" --stufe 0 > "$D/k.txt" 2>&1 || { bad "kernel"; tail -5 "$D/k.txt"; finish; }
fi
head -c $((FILE_MIB * 1048576)) /dev/urandom > "$D/big.bin"
WANT=$(python3 -I -c 'import sys
s = 0
for b in open(sys.argv[1], "rb").read():
    s = (s * 31 + b) & 0xFFFFFFFFFFFFFFFF
print(s)' "$D/big.bin")

run() {
    local name=$1 arg=$2
    printf '/bin/touch %s\necho ==END==\n' "$arg" > "$D/s-$name.sh"
    local spec="/bin/ /t/ /tmp/ /proc/ /dev/ /var/ /bin/sh=$D/bin/sh.elf /bin/echo=$D/bin/echo.elf /bin/touch=$D/bin/touch.elf"
    bash tools/mkfsfi/mkfs.sh build "$D/$name.img" 32768 $spec "/t/s.sh=$D/s-$name.sh" "/t/big=$D/big.bin" > "$D/mkfs.txt" 2>&1 \
        || { bad "mkfs"; tail -3 "$D/mkfs.txt"; finish; }
    timeout 240 qemu-system-x86_64 -accel "$OSUM_QEMU_ACCEL" -smp 1 -kernel "$K" -m 512 \
        -append "osum nokbd vfs script=sh /t/s.sh;exit" \
        -serial "file:$D/o-$name.txt" -display none -no-reboot \
        -drive "file=$D/$name.img,format=raw,if=none,id=d0" -device nvme,drive=d0,serial=fault \
        -trace "pci_nvme_read,file=$D/$name.trace" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    touch "$D/$name.trace"
    tr -cd '\11\12\15\40-\176' < "$D/o-$name.txt" > "$D/$name.log"
    commands[$name]=$(grep -c pci_nvme_read "$D/$name.trace")
    sectors[$name]=$(grep -oE 'nlb [0-9]+' "$D/$name.trace" | awk '{s+=$2} END {print s+0}')
}
declare -A commands sectors

echo "== 2. runs =="
run control ""
run fault /t/big

echo "== 3. checks =="
for n in control fault; do
    grep -aq "==END==" "$D/$n.log" && ok "$n: script finished" || bad "$n: script did not finish"
done
grep -aq "^SUM $WANT" "$D/fault.log" && ok "mapped bytes match the file" || bad "mapped bytes differ from the file"
extra_commands=$(( commands[fault] - commands[control] ))
extra_sectors=$(( sectors[fault] - sectors[control] ))
echo "  paging in $FILE_MIB MiB: $extra_commands commands, $extra_sectors sectors (control: ${commands[control]}/${sectors[control]})"
[ "$extra_sectors" -ge $((FILE_MIB * 2048)) ] && ok "the file was really read from disk" || bad "file not read from disk"
[ "$extra_commands" -le "$MAX_COMMANDS" ] && ok "at most $MAX_COMMANDS commands" || bad "$extra_commands commands, limit $MAX_COMMANDS"
[ "$extra_sectors" -le "$MAX_SECTORS" ] && ok "at most $MAX_SECTORS sectors" || bad "$extra_sectors sectors, limit $MAX_SECTORS"
finish
