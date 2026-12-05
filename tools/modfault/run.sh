#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="${FIRNLIB:-$(pwd)/lib}"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasre() { grep -qaE -- "$2" "$1" && ok "$3" || bad "$3 -- /$2/ missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is there" || ok "$3"; }
command -v qemu-system-x86_64 >/dev/null || { echo "MODFAULT: skipped, no qemu"; exit 0; }
. tools/lib/tmpdir.sh
D=$(mktemp -d); osum_tmp_guard "" "$D"
. tools/lib/firnenv.sh
ACC=tcg; [ -w /dev/kvm ] && ACC=kvm
fin() { echo "MODFAULT: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit $?; }

bash tools/module/build.sh "$D/faultdemo.omod" --source module/store/faultdemo.fi > "$D/m.txt" 2>&1 && ok "faultdemo module builds and is signed" || { bad "faultdemo module"; tail -5 "$D/m.txt"; fin; }
PROGS="sh cat echo drvctl"
mkdir -p "$D/bin" "$D/pk"
bash tools/sync/build.sh "$D/bin" 0 $PROGS > "$D/p.txt" 2>&1 && ok "programs build" || { bad "programs"; head -10 "$D/p.txt"; fin; }
python3 tools/drvstore/mkpkg.py build "$D/pk" --module "$D/faultdemo.omod" --name faultdemo --match "pci 1234:11e8" > /dev/null
if [ -n "${MODFAULT_KERNEL:-}" ]; then cp "$MODFAULT_KERNEL" "$D/k0.img"; ok "kernel supplied"; else
    ./tools/build-kernel.sh "$D/k0.img" --stufe 0 --testbed > "$D/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.txt"; fin; }
fi
cat > "$D/s.sh" <<'EOS'
echo ==RUN==
drvctl load faultdemo
drvctl load faultdemo
cat /proc/drivers
echo ==END==
EOS
files="/lib/drivers/ /lib/drivers/faultdemo/"
for f in $(ls "$D/pk/faultdemo"); do files="$files /lib/drivers/faultdemo/$f=$D/pk/faultdemo/$f"; done
bash tools/mkfsfi/mkfs.sh build "$D/d.img" 20000 /lib/ \
    /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ \
    $(for p in $PROGS; do echo "/bin/$p=$D/bin/$p.elf"; done) \
    "/t/s.sh=$D/s.sh" $files > "$D/mkfs.txt" 2>&1 || tail -3 "$D/mkfs.txt"
timeout 150 qemu-system-x86_64 -accel "$ACC" -smp 1 -kernel "$D/k0.img" -m 512 \
    -append "osum vfs script=sh /t/s.sh;exit" \
    -serial "file:$D/o.txt" -display none -no-reboot -vga none -device bochs-display -device edu \
    -drive "file=$D/d.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
tr -cd '\11\12\15\40-\176' < "$D/o.txt" > "$D/o.klar"
has "$D/o.klar" "faultdemo: run" "the module entry ran"
hasre "$D/o.klar" 'module: fault .* vec 14 at 0x[0-9a-f]+ cr2 0x0*431bde820c7' "the fault is reported with module name, offset and address"
hasnot "$D/o.klar" "EXCEPTION" "the kernel did not stop"
has "$D/o.klar" "==END==" "the script ran to the end"
[ "$(grep -caF 'faultdemo: run' "$D/o.klar")" -eq 1 ] && ok "the faulted module is never entered again" || bad "module entered more than once"
has "$D/o.klar" "load faultdemo none" "the second load is refused: package retired"
fin
