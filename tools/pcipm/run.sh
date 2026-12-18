#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/pcipm/run.sh -- PCIe power management gate: /proc/interrupts, ASPM, D3hot, NVMe APST (+ counter-proofs).
#   bash tools/pcipm/run.sh      (PCIPM_IMG=<osum.mb> skips the kernel build)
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
. tools/lib/firnenv.sh
. tools/lib/qemu.sh
finish() { echo "PCIPM: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit $?; }

PROGS="sh cat echo"
mkdir -p "$D/bin"
bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/b.txt" 2>&1 && ok "programs build" || { bad "programs"; head -10 "$D/b.txt"; finish; }
if [ -n "${PCIPM_IMG:-}" ]; then IMG=$PCIPM_IMG; else
    IMG="$D/k0.img"
    ./tools/build-kernel.sh "$IMG" > "$D/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.txt"; finish; }
fi
cat > "$D/s.sh" <<'EOS'
echo ==INT==
cat /proc/interrupts
echo ==PCIE==
cat /proc/pcie
echo ==NVME==
cat /proc/nvme
echo ==END==
EOS
bash tools/mkfsfi/mkfs.sh build "$D/d.img" 20000 /lib/ \
    "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf" \
    /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ \
    $(for p in $PROGS; do echo "/bin/$p=$D/bin/$p.elf"; done) \
    "/t/s.sh=$D/s.sh" > "$D/mkfs.txt" 2>&1 || tail -3 "$D/mkfs.txt"

runwm() { # name smp extra-words [qemu args]: desktop boot, so the script runs after all cores are up
    local name=$1 smp=$2 words=$3; shift 3
    cp "$D/d.img" "$D/d-$name.img"
    timeout 150 $QEMU_X86 -smp "$smp" -kernel "$IMG" -m 512 \
        -append "osum vfs bus gfx wm wig desk wmshell wmdauer wigapp=/bin/sh,/t/s.sh wighalt=60 r3alle nokbd $words" \
        -serial "file:$D/o-$name.txt" -display none -no-reboot -vga std \
        -drive "file=$D/d-$name.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 "$@" >/dev/null 2>&1
    tr -cd '\11\12\15\40-\176' < "$D/o-$name.txt" > "$D/$name.txt"
}

PM_QEMU=(-machine q35 -device pcie-root-port,id=rp1,chassis=1 -drive "file=$D/nv.img,if=none,id=n0,format=raw"
    -device nvme,drive=n0,serial=pm01,bus=rp1)
dd if=/dev/zero of="$D/nv.img" bs=1M count=0 seek=64 status=none
section() { awk -v a="==$1==" -v b="==$2==" 'index($0,a){f=1;next} index($0,b){f=0} f' "$3"; }

echo "== 1. /proc/interrupts: every core has a column =="
runwm base 8 "" "${PM_QEMU[@]}"
section INT PCIE "$D/base.txt" > "$D/int.txt"
has "$D/int.txt" "CPU7" "header lists CPU7 (8 cores)"
has "$D/int.txt" "Local timer interrupts" "local timer row is there"
COLS=$(awk '/LOC:/{n=0; for (i=2;i<=NF;i++) if ($i ~ /^[0-9]+$/) n++; print n}' "$D/int.txt")
[ "${COLS:-0}" -eq 8 ] && ok "local timer row has 8 counters" || bad "local timer row has ${COLS:-0} counters"

echo "== 2. /proc/pcie + /proc/nvme power lines =="
section PCIE NVME "$D/base.txt" > "$D/pcie.txt"
section NVME END "$D/base.txt" > "$D/nvme.txt"
echo "  INFO  $(grep -a -m1 "^aspm=" "$D/pcie.txt") | $(grep -a -m1 "^d3hot=" "$D/pcie.txt") | $(grep -a -m1 "^apst=" "$D/nvme.txt")"
has "$D/pcie.txt" "aspm=" "/proc/pcie reports aspm="
has "$D/pcie.txt" "d3hot=" "/proc/pcie reports d3hot="
has "$D/pcie.txt" "noaspm=0" "ASPM policy not disabled by default"
has "$D/pcie.txt" "l1ss=0 word=0" "L1 substates stay untouched without the word pcil1ss"
hasnot "$D/pcie.txt" "l1ss link" "no substate link line without the word"
has "$D/nvme.txt" "apst=" "/proc/nvme reports apst="
has "$D/nvme.txt" "ready=1" "NVMe still ready with the APST step in init"

echo "== 3. opt-outs (counter-proofs) =="
runwm noaspm 8 "noaspm" "${PM_QEMU[@]}"
section PCIE NVME "$D/noaspm.txt" > "$D/pcie-off.txt"
has "$D/pcie-off.txt" "noaspm=1" "noaspm: policy reports the opt-out"
has "$D/pcie-off.txt" "aspm=0" "noaspm: no link touched"
runwm noapst 8 "noapst" "${PM_QEMU[@]}"
section NVME END "$D/noapst.txt" > "$D/nvme-off.txt"
has "$D/nvme-off.txt" "apst=3" "noapst: APST left off (state 3)"

echo "== 4. opt-in pcil1ss: one substate line per ASPM link =="
runwm pcil1ss 8 "pcil1ss" "${PM_QEMU[@]}"
section PCIE NVME "$D/pcil1ss.txt" > "$D/pcie-l1ss.txt"
has "$D/pcie-l1ss.txt" "word=1" "pcil1ss: the word is reported"
LINKS=$(sed -n 's/^aspm=\([0-9]*\).*/\1/p' "$D/pcie-l1ss.txt" | head -1)
LINES=$(grep -ac "^l1ss link" "$D/pcie-l1ss.txt")
[ "${LINKS:-x}" = "${LINES:-y}" ] && ok "pcil1ss: $LINES substate line(s) for $LINKS ASPM link(s)" || bad "pcil1ss: $LINES substate lines for ${LINKS:-?} ASPM links"
echo "  INFO  $(grep -a -m1 "^l1ss link" "$D/pcie-l1ss.txt" || echo 'no link line (QEMU root port has no ASPM link)')"
finish
