#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Power cut with unlinked but open files (kernel/fs/fs/fscorphan.fi): the next boots must give inodes and blocks back.
#
#   /root/jarvis/bin/heavy bash tools/orphan/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
firnenv_need_firnc1
. tools/lib/kernelbase.sh
export OSUM_KERNEL_BASE=${OSUM_KERNEL_BASE-$OSUM_PRODUCT_KERNEL_BASE}
D=$(mktemp -d)
QPID=""
trap '[ -z "$QPID" ] || kill -9 "$QPID" 2>/dev/null; rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$*"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$*"; }
finish() { echo "ORPHAN: $pass passed, $fail failed"; [ "$fail" = 0 ]; exit; }
QEMU=${QEMU_X86:-qemu-system-x86_64}
KVM=(); [ -w /dev/kvm ] && KVM=(-accel kvm -cpu host)
for t in musl-gcc "$QEMU" python3; do command -v "$t" >/dev/null 2>&1 || { echo "ORPHAN: $t missing, skipped"; exit 0; }; done
LDREAL=$(readlink -f "${LDSO:-/lib/ld-musl-x86_64.so.1}" 2>/dev/null || true)
[ -r "$LDREAL" ] || LDREAL=/usr/lib/x86_64-linux-musl/libc.so
[ -r "$LDREAL" ] || { echo "ORPHAN: no musl libc.so, skipped"; exit 0; }
BBDYN=""

mkdir -p "$D/bin"
musl-gcc -O1 -o "$D/bin/t_orphan" tools/orphan/t_orphan.c || { bad "t_orphan does not build"; finish; }
. tools/unterbau/image.sh
build_kernel "$PWD" "$D/k.mb" || { bad "the kernel does not build"; tail -8 "$D/k.mb.log"; finish; }
UB_MKFSX=--journal build_image "$PWD" "$D/img" || { bad "no image"; cat "$D/img/mkfs.txt"; finish; }
DISK=$D/img/disk.img

qemu_on() { # qemu_on <script> <serial-log>
    exec timeout 120 "$QEMU" "${KVM[@]}" -kernel "$D/k.mb" -m 512 \
        -append "osum vfs nokbd nosched noproc nofs script=$1;exit" -serial "file:$2" -display none -no-reboot \
        -drive "file=$DISK,format=raw,if=ide,index=0,cache=directsync" -device isa-debug-exit,iobase=0xf4,iosize=0x04
}
state() { python3 tools/orphan/inspect.py "$DISK" "$@"; }
val() { sed -n "s/^$1=//p" <<< "$2"; }
want() { # want <label> <got> <expected>
    if [ "$2" = "$3" ]; then ok "$1: $2"; else bad "$1: '$2', expected '$3'"; fi
}
structure() { # structure <label>
    if python3 tools/fsrobust/check.py struktur "$DISK" > "$D/check.txt" 2>&1; then ok "$1: structure clean"
    else bad "$1: structure damaged"; sed 's/^/        /' "$D/check.txt"; fi
}
churn_boot() { # churn_boot <log> [command]
    ( qemu_on "/bin/t_orphan ${2:-churn}" "$1" ) >/dev/null 2>&1
    grep -a -q '^T orphan.churned PASS' "$1" && ok "boot after the cut created and removed names" || { bad "churn did not run"; tail -15 "$1"; }
}

echo "== 1. reference: two clean boots (the system writes new files of its own on the second one) =="
churn_boot "$D/prep.ser" prep
churn_boot "$D/ref.ser"
base=$(state)

echo "== 2. unlink while open or mapped, then cut the power =="
( qemu_on /bin/t_orphan "$D/hold.ser" ) >/dev/null 2>&1 &
QPID=$!
for _ in $(seq 600); do
    grep -a -q '^T orphan.ready PASS' "$D/hold.ser" 2>/dev/null && break
    kill -0 "$QPID" 2>/dev/null || break
    sleep 0.2
done
pkill -9 -P "$QPID" 2>/dev/null; kill -9 "$QPID" 2>/dev/null; wait "$QPID" 2>/dev/null; QPID=""
grep -a -q '^T orphan.ready PASS' "$D/hold.ser" && ok "guest reached the cut point" || { bad "guest never became ready"; tail -20 "$D/hold.ser"; finish; }
inos=$(grep -a -o '^T orphan\.[a-z]* PASS ino=[0-9]*' "$D/hold.ser" | sed 's/.*ino=//' | tr '\n' ' ')
want "files left without a name" "$(wc -w <<< "$inos")" 3
cut=$(state $inos)
# Proves that the inspection can see an orphan at all.
want "nameless inodes on disk after the cut" "$(val nameless "$cut")" 3
structure "after the cut"

echo "== 3. next boot =="
churn_boot "$D/churn.ser"
after=$(state $inos)
want "nameless inodes" "$(val nameless "$after")" 0
want "allocated inodes" "$(val inodes "$after")" "$(val inodes "$base")"
want "allocated blocks" "$(val blocks "$after")" "$(val blocks "$base")"
want "untouched file keeps its content" "$(val keep "$after")" 65536:65536
for i in $inos; do want "inode $i" "$(val "ino$i" "$after")" free; done
structure "after the sweep"
finish
