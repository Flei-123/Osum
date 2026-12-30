#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/tmpdir.sh
BUILD=${1:?deqp build directory (deqp-build.sh output)}
OUT=${2:?output directory}
LIN=${LINUX_REF:-/root/abbilder/svl/lin}
FXROOT=${MESA_ROOT:-/root/fxhp/fx-root}
PKG=${MESA_PKG:-/root/fxhp/mesa-26.1.6}
GROUPS_FILE=${DEQP_GROUPS:-tools/mesa/deqp-groups.txt}
T=$(mktemp -d)
XPID=""
trap '[ -n "$XPID" ] && kill "$XPID" 2>/dev/null; rm -rf "$T"' EXIT
mkdir -p "$OUT"
[ -x "$BUILD/deqp/deqp-gles2" ] || { echo "DEQPLINUX: no dEQP build in $BUILD"; exit 1; }
link_tree "$FXROOT" "$T/root" && cp -a --remove-destination "$PKG/root/." "$T/root/" && cp -r "$BUILD/deqp" "$T/root/deqp" || { echo "DEQPLINUX: staging failed"; exit 1; }
cp "$GROUPS_FILE" "$T/root/etc/deqp-groups.txt"
cp "${GUEST_SCRIPT:-tools/mesa/guest-deqp.sh}" "$T/root/etc/fx-deqp.sh"
mke2fs -q -t ext4 -d "$T/root" -L fxroot "$T/fx.ext4" ${DEQP_LINUX_IMAGE_MB:-1400}M || { echo "DEQPLINUX: mke2fs failed"; exit 1; }
if ! debugfs -R "cat /usr/bin/linit-gpu" "$LIN/debroot.ext4" 2>/dev/null | cmp -s - tools/mesa/linit-gpu.sh; then
    printf "rm /usr/bin/linit-gpu\n" | debugfs -w -f - "$LIN/debroot.ext4" > /dev/null 2>&1
    printf 'write %s /usr/bin/linit-gpu\nset_inode_field /usr/bin/linit-gpu mode 0100755\n' "$PWD/tools/mesa/linit-gpu.sh" | debugfs -w -f - "$LIN/debroot.ext4" > "$OUT/debugfs.log" 2>&1
fi
Xvfb -displayfd 3 -screen 0 1280x1024x24 -nolisten tcp 3>"$T/xdisplay" > /dev/null 2>&1 &
XPID=$!
for _ in $(seq 50); do [ -s "$T/xdisplay" ] && break; sleep 0.1; done
export DISPLAY=":$(head -n1 "$T/xdisplay")"
timeout "${TMO:-3000}" qemu-system-x86_64 -accel kvm -cpu host -smp "${SMP:-1}" -m "${MEMM:-3072}" -kernel "$LIN/vmlinuz" -initrd "$LIN/initrd" \
    -append "root=UUID=$(cat "$LIN/debuuid.txt") rw rootfstype=ext4 console=ttyS0 quiet panic=1 init=/usr/bin/linit-gpu fxl=fxroot" \
    -device ich9-ahci,id=ahci0 -drive "file=$LIN/debroot.ext4,format=raw,if=none,id=hd0,snapshot=on" -device ide-hd,drive=hd0,bus=ahci0.0 \
    -drive "file=$T/fx.ext4,format=raw,if=none,id=hd1,snapshot=on" -device ide-hd,drive=hd1,bus=ahci0.1 \
    -vga none -device virtio-vga-gl -display gtk,gl=on -no-reboot -serial "file:$OUT/ser.txt" -monitor none > "$OUT/qemu.txt" 2>&1 &
QPID=$!
while kill -0 "$QPID" 2>/dev/null; do
    grep -aq FX-END "$OUT/ser.txt" 2>/dev/null && { sleep 3; kill "$QPID" 2>/dev/null; break; }
    sleep 2
done
wait "$QPID" 2>/dev/null
tr -cd '\11\12\15\40-\176' < "$OUT/ser.txt" | tr -d '\r' > "$OUT/ser.clean"
echo "DEQPLINUX: done (out $OUT)"
