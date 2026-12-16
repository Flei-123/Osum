#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is there" || ok "$3"; }
D=$(mktemp -d)
trap 'rm -rf "$D"' EXIT
: "${OSUM_QEMU_ACCEL:=tcg}"
[ -e /dev/kvm ] && [ "$OSUM_QEMU_ACCEL" = tcg ] && OSUM_QEMU_ACCEL=kvm
. tools/lib/firnenv.sh
finish() { echo "NVMEINIT: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit $?; }

echo "== 1. build =="
PROGS="sh cat echo shasum grep"
mkdir -p "$D/bin"
bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/b.txt" 2>&1 && ok "programs build" || { bad "programs"; head -10 "$D/b.txt"; finish; }
./tools/build-kernel.sh "$D/k.img" --stufe 0 > "$D/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.txt"; finish; }

# 128 KiB payload (> 256 sectors, exercises queue wrap-around well past small MQES=16)
head -c 131072 /dev/urandom > "$D/payload.bin"
WANT=$(sha256sum "$D/payload.bin" | cut -d' ' -f1)
cat > "$D/s.sh" <<'EOF'
echo ==NVME==
cat /proc/nvme
echo ==PARTS==
cat /proc/partitions
echo ==KLOG==
grep nvme /proc/klog
echo ==HASH==
shasum /t/payload
cat /t/payload > /tmp/copy
shasum /tmp/copy
echo ==END==
EOF
SPEC="/bin/ /t/ /tmp/ /proc/ /dev/ /var/"
for p in $PROGS; do SPEC="$SPEC /bin/$p=$D/bin/$p.elf"; done
bash tools/mkfsfi/mkfs.sh build "$D/d.img" 16384 $SPEC "/t/s.sh=$D/s.sh" "/t/payload=$D/payload.bin" > "$D/mkfs.txt" 2>&1 \
    && ok "image built" || { bad "mkfs"; tail -3 "$D/mkfs.txt"; finish; }

run_qemu() {
    local name=$1 words=$2; shift 2
    timeout 180 qemu-system-x86_64 -accel "$OSUM_QEMU_ACCEL" -smp 1 -kernel "$D/k.img" -m 512 \
        -append "osum nokbd vfs $words script=sh /t/s.sh;exit" \
        -serial "file:$D/o-$name.txt" -display none -no-reboot \
        "$@" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    tr -cd '\11\12\15\40-\176' < "$D/o-$name.txt" > "$D/$name.klar"
}

section() {
    awk "/^==$2==/{f=1;next}/^==/{f=0}f" "$1"
}

echo "== 2. runs =="
cp "$D/d.img" "$D/d-normal.img"
run_qemu normal "" -drive "file=$D/d-normal.img,format=raw,if=none,id=d0" -device nvme,drive=d0,serial=nv0

cp "$D/d.img" "$D/d-clearmse.img"
run_qemu clearmse "nvmeclearmse" -drive "file=$D/d-clearmse.img,format=raw,if=none,id=d0" -device nvme,drive=d0,serial=nv1

cp "$D/d.img" "$D/d-poll.img"
run_qemu poll "nvmenomsix" -drive "file=$D/d-poll.img,format=raw,if=none,id=d0" -device nvme,drive=d0,serial=nv2

cp "$D/d.img" "$D/d-smallmqes.img"
run_qemu smallmqes "nvmesmallmqes" -drive "file=$D/d-smallmqes.img,format=raw,if=none,id=d0" -device nvme,drive=d0,serial=nv3

cp "$D/d.img" "$D/d-nsid2.img"
run_qemu nsid2 "" -drive "file=$D/d-nsid2.img,format=raw,if=none,id=d0" -device nvme,id=nv4,serial=nv4 -device nvme-ns,bus=nv4,drive=d0,nsid=2

cp "$D/d.img" "$D/d-lba4k.img"
run_qemu lba4k "" -drive "file=$D/d-lba4k.img,format=raw,if=none,id=d0" -device nvme,drive=d0,serial=nv5,logical_block_size=4096,physical_block_size=4096

cp "$D/d.img" "$D/d-badcap.img"
cp "$D/d.img" "$D/d-badcap-nvme.img"
run_qemu badcap "nvmebadcap" -drive "file=$D/d-badcap.img,format=raw,if=none,id=a0d" -device ahci,id=a0 -device ide-hd,drive=a0d,bus=a0.0 -drive "file=$D/d-badcap-nvme.img,format=raw,if=none,id=n0" -device nvme,drive=n0,serial=bad

cp "$D/d.img" "$D/d-nonvme.img"
run_qemu nonvme "" -drive "file=$D/d-nonvme.img,format=raw,if=ide,index=0"

[ -n "${NVMEINIT_DUMP:-}" ] && cp "$D"/*.klar "$NVMEINIT_DUMP"/

echo "== 3. checks =="
for n in normal clearmse poll smallmqes nsid2 lba4k; do
    has "$D/$n.klar" "rootsel: nvme" "$n: root on nvme"
    has "$D/$n.klar" "==END==" "$n: script finished"
    has "$D/$n.klar" "$WANT  /t/payload" "$n: payload sha256 matches"
    has "$D/$n.klar" "$WANT  /tmp/copy" "$n: written copy sha256 matches"
    section "$D/$n.klar" NVME > "$D/$n.nvme"
    section "$D/$n.klar" PARTS > "$D/$n.parts"
    section "$D/$n.klar" KLOG > "$D/$n.klog"
    has "$D/$n.nvme" "present=1" "$n: /proc/nvme present=1"
    has "$D/$n.nvme" "ready=1" "$n: /proc/nvme ready=1"
    has "$D/$n.nvme" "fail_step=none" "$n: /proc/nvme fail_step=none"
    has "$D/$n.nvme" "status=0x0000" "$n: /proc/nvme status=0x0000"
    has "$D/$n.parts" "nvme0" "$n: /proc/partitions lists nvme0"
done

# All 16 /proc/nvme keys on normal run
for k in present= ready= fail_step= bdf= bar0=0x cap=0x csts=0x mqes= qdepth= msix= poll= ns_count= nsid= blocks= lbads= status=0x; do
    has "$D/normal.nvme" "$k" "normal /proc/nvme has key $k"
done
has "$D/normal.nvme" "qdepth=64" "normal: qdepth=64"
has "$D/normal.nvme" "msix=1" "normal: msix=1"
has "$D/normal.nvme" "poll=0" "normal: poll=0"
has "$D/normal.nvme" "nsid=1" "normal: nsid=1"
has "$D/normal.nvme" "lbads=9" "normal: lbads=9"
has "$D/normal.nvme" "blocks=16384" "normal: blocks=16384"
has "$D/normal.klog" "nvme: controller found, BAR0 " "normal: klog logs BAR0"
has "$D/normal.klog" "nvme: ready, blocks/qdepth=" "normal: klog logs ready"

# Counter-probe: clearmse proves MSE+BusMaster enabled before CAP read
hasnot "$D/clearmse.nvme" "cap=0xffffffffffffffff" "clearmse: CAP readable after MSE enable"

# Counter-probe: msix-fail -> polling fallback
has "$D/poll.nvme" "msix=0" "poll fallback: msix=0"
has "$D/poll.nvme" "poll=1" "poll fallback: poll=1"
has "$D/poll.klog" "msix unavailable" "poll fallback: klog records msix fallback"
has "$D/poll.klog" "using polling" "poll fallback: klog records polling fallback"

# Counter-probe: small MQES (< 64) clamped instead of failing
has "$D/smallmqes.nvme" "mqes=16" "smallmqes: mqes=16"
has "$D/smallmqes.nvme" "qdepth=16" "smallmqes: qdepth clamped to 16"

# Real QEMU non-1 NSID discovery
has "$D/nsid2.nvme" "nsid=2" "nsid2: active namespace nsid=2 selected"
has "$D/nsid2.nvme" "ns_count=1" "nsid2: ns_count=1"

# Real QEMU 4096-byte logical block size
has "$D/lba4k.nvme" "lbads=12" "lba4k: lbads=12 (4096B)"
has "$D/lba4k.nvme" "blocks=2048" "lba4k: native 4K block count=2048"

# Counter-probe: init failure (badcap) -> clear English klog + /proc/nvme fail_step + NO nvme0/ram0 leak in /proc/partitions
section "$D/badcap.klar" NVME > "$D/badcap.nvme"
section "$D/badcap.klar" PARTS > "$D/badcap.parts"
section "$D/badcap.klar" KLOG > "$D/badcap.klog"
has "$D/badcap.klar" "==END==" "badcap: fallback AHCI boot finished"
has "$D/badcap.nvme" "present=1" "badcap: /proc/nvme present=1"
has "$D/badcap.nvme" "ready=0" "badcap: /proc/nvme ready=0"
has "$D/badcap.nvme" "fail_step=cap" "badcap: /proc/nvme fail_step=cap"
has "$D/badcap.nvme" "cap=0xffffffffffffffff" "badcap: /proc/nvme cap=0xffffffffffffffff"
has "$D/badcap.nvme" "blocks=0" "badcap: /proc/nvme blocks=0"
has "$D/badcap.klog" "nvme: init failed at cap, cap/csts=0xffffffffffffffff" "badcap: klog has English error with step and register"
hasnot "$D/badcap.parts" "nvme0" "badcap: /proc/partitions does not leak ram0/root size onto nvme0"

# Counter-probe: no NVMe device attached
section "$D/nonvme.klar" NVME > "$D/nonvme.nvme"
section "$D/nonvme.klar" PARTS > "$D/nonvme.parts"
has "$D/nonvme.klar" "==END==" "nonvme: IDE boot finished"
has "$D/nonvme.nvme" "present=0" "nonvme: /proc/nvme present=0"
has "$D/nonvme.nvme" "ready=0" "nonvme: /proc/nvme ready=0"
has "$D/nonvme.nvme" "bdf=none" "nonvme: /proc/nvme bdf=none"
hasnot "$D/nonvme.parts" "nvme0" "nonvme: /proc/partitions does not list nvme0"

finish
