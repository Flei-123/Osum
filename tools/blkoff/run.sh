#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/blkoff/run.sh -- restart and power-off close the drives first (kernel/block/blkoff.fi).
#
# NVMe: QEMU's trace must show CC.SHN being set; AHCI: FLUSH CACHE EXT and STANDBY IMMEDIATE must reach the disk.
# A controller that never confirms (boot word nvmeoffhang) may delay the restart by the time limit only.
#
# usage: bash tools/blkoff/run.sh   (KERNEL=<k.mb> takes a built kernel; OLDREF=<ref> is the counter-proof, empty: none)
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
. tools/lib/summary.sh; summary_begin BLKOFF
export FIRNLIB="$PWD/lib"
OLDREF=${OLDREF-31ced595c}
# The kernel's limit is 5 s for the flush plus 5 s for the confirmation; the rest is noise of a loaded host.
MAX_HANG_MS=${MAX_HANG_MS:-16000}
pass=0
fail=0
ok() { echo "  ok   $1"; pass=$((pass + 1)); }
bad() { echo "  FAIL $1"; fail=$((fail + 1)); }
D=$(mktemp -d)
trap 'summary_guard; rm -rf "$D"; summary_exit_status || exit 1' EXIT
trap 'exit 1' HUP INT TERM
ACCEL=tcg; [ -w /dev/kvm ] && ACCEL=kvm

if [ -n "${KERNEL:-}" ]; then
    cp "$KERNEL" "$D/new.mb"
else
    bash tools/build-kernel.sh "$D/new.mb" --stufe 0 > "$D/k.log" 2>&1 || { echo "BLKOFF: kernel build failed"; tail -8 "$D/k.log"; exit 1; }
fi
PROGS="sh reboot shutdown"
mkdir -p "$D/bin"
bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/progs.log" 2>&1 || { echo "BLKOFF: building programs failed"; head -8 "$D/progs.log"; exit 1; }
SPEC="/bin/ /t/ /tmp/ /proc/ /dev/ /var/ /run/"
for p in $PROGS; do SPEC="$SPEC /bin/$p=$D/bin/$p.elf"; done
echo "reboot -f" > "$D/reboot.sh"
echo "shutdown -f" > "$D/poweroff.sh"
bash tools/mkfsfi/mkfs.sh build "$D/disk.img" 16384 $SPEC "/t/reboot.sh=$D/reboot.sh" "/t/poweroff.sh=$D/poweroff.sh" \
    > "$D/mkfs.log" 2>&1 || { echo "BLKOFF: mkfs failed"; tail -5 "$D/mkfs.log"; exit 1; }

now_ms() { date +%s%3N; }

# boot <kernel> <tag> <nvme|ahci> <script> [words]; leaves <tag>.ser, <tag>.trace and <tag>.ms (power line to exit)
boot() {
    local kernel=$1 tag=$2 bus=$3 script=$4 words=${5:-}
    local -a dev=(-device nvme,drive=d0,serial=blkoff)
    [ "$bus" = ahci ] && dev=(-device ahci,id=a0 -device ide-hd,drive=d0,bus=a0.0)
    cp "$D/disk.img" "$D/$tag.img"
    timeout 240 qemu-system-x86_64 -machine q35 -accel "$ACCEL" -m 512 -kernel "$kernel" \
        -append "osum vfs nokbd $words script=sh /t/$script.sh;exit" -serial "file:$D/$tag.ser" -display none -no-reboot \
        -drive "file=$D/$tag.img,format=raw,if=none,id=d0" "${dev[@]}" \
        -trace "pci_nvme_mmio_shutdown_set" -trace "ide_exec_cmd" -D "$D/$tag.trace" >/dev/null 2>&1 &
    local pid=$! seen=0
    while kill -0 "$pid" 2>/dev/null; do
        [ "$seen" = 0 ] && grep -aq "^power: " "$D/$tag.ser" 2>/dev/null && seen=$(now_ms)
        sleep 0.1
    done
    wait "$pid" 2>/dev/null
    [ "$seen" = 0 ] && seen=$(now_ms)
    echo $(($(now_ms) - seen)) > "$D/$tag.ms"
    touch "$D/$tag.trace"
}

has() { grep -aq "$2" "$D/$1"; }

for path in reboot poweroff; do
    boot "$D/new.mb" "nvme-$path" nvme "$path"
    if has "nvme-$path.trace" pci_nvme_mmio_shutdown_set; then ok "nvme $path: controller told about the shutdown"; else bad "nvme $path: no CC.SHN in the trace"; fi
    if has "nvme-$path.ser" "nvme: shutdown done"; then ok "nvme $path: controller confirmed"; else bad "nvme $path: no confirmation ($(grep -a "^nvme: \|^power: " "$D/nvme-$path.ser" | tail -n 3 | tr "\n" " "))"; fi
    boot "$D/new.mb" "ahci-$path" ahci "$path"
    if has "ahci-$path.trace" "cmd 0xea" && has "ahci-$path.trace" "cmd 0xe0"; then ok "ahci $path: flush and standby reached the disk"; else bad "ahci $path: flush or standby missing"; fi
    if has "ahci-$path.ser" "ahci: shutdown done"; then ok "ahci $path: drive took both"; else bad "ahci $path: no confirmation"; fi
done

boot "$D/new.mb" hang nvme reboot nvmeoffhang
if has hang.ser "nvme: shutdown timed out"; then ok "hang: the time limit ran out"; else bad "hang: no timeout reported"; fi
if [ "$(cat "$D/hang.ms")" -le "$MAX_HANG_MS" ]; then ok "hang: restart after $(cat "$D/hang.ms") ms"; else bad "hang: restart took $(cat "$D/hang.ms") ms"; fi
if has hang.ser "nvme: controller reset"; then bad "hang: the controller was reset while closing"; else ok "hang: no reset while closing"; fi

if [ -n "$OLDREF" ]; then
    git worktree add --detach "$D/old" "$OLDREF" > /dev/null 2>&1 || { echo "BLKOFF: cannot check out $OLDREF"; exit 1; }
    (cd "$D/old" && bash tools/build-kernel.sh "$D/old.mb" --stufe 0) > "$D/old.log" 2>&1
    git worktree remove --force "$D/old" > /dev/null 2>&1
    if [ -s "$D/old.mb" ]; then
        boot "$D/old.mb" old nvme reboot
        if has old.trace pci_nvme_mmio_shutdown_set; then bad "counter-proof: $OLDREF already shuts the drive down"; else ok "counter-proof: $OLDREF resets without telling the drive"; fi
    else
        bad "counter-proof: kernel of $OLDREF does not build"
    fi
fi

summary_emit "$pass" "$fail" 12
echo "BLKOFF $pass passed, $fail failed"
[ "$fail" -eq 0 ]
