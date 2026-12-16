#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
. tools/lib/firnenv.sh
mkdir -p "$T/usr" "$T/bin" "$T/c"
cp -r kernel/user/. "$T/usr/"
cp tools/bootconf/bootconftest.fi tools/bootconf/bootmigratetest.fi "$T/usr/"
USRC="$T/usr" bash tools/sync/build.sh "$T/bin" 0 bootconftest bootmigratetest cat shasum sh echo > "$T/b.txt" 2>&1 && ok "programs build" || { bad "programs build"; head -15 "$T/b.txt"; echo "BOOTCONF: $pass passed, $fail failed"; exit 1; }
./tools/build-kernel.sh "$T/k0.img" --stufe 0 > "$T/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel build"; echo "BOOTCONF: $pass passed, $fail failed"; exit 1; }

ENTRY='kernel /osum.mb\ncmdline modfs osum gfx wm script=x\n'
printf "timeout 5\ndefault 1\n\nentry Prod\n$ENTRY" > "$T/c/single.conf"
printf "timeout 5\n\nentry Prod\n$ENTRY" > "$T/c/nodef.conf"
printf "timeout 5\ndefault 1\n\nentry Prod\n$ENTRY\nentry Other\nkernel /osum.mb\n" > "$T/c/dual.conf"
printf "timeout 5\r\ndefault 1\r\n\r\nentry Prod\r\nkernel /osum.mb\r\ncmdline a\r\n\r\nentry Other\r\nkernel /osum.mb\r\n" > "$T/c/crlf.conf"
printf "timeout 5\ndefault 1\n\nentry Prod\nkernel /osum.mb\ncmdline a" > "$T/c/noeol.conf"
printf "default 1\nentry Prod\n$ENTRY\nentry Prod (update)\nkernel /osum-b.mb\ncmdline old\n\nentry Third\nkernel /osum.mb\n" > "$T/c/hasb.conf"
printf "default 1\n\nentry Prod\nkernel /EFI/prod/osum.mb\ncmdline a safeauto\n\nentry Prod (update)\nkernel /EFI/prod/osum-b.mb\ncmdline old\n\nentry Prev\nkernel /EFI/prod/osum.mb\ncmdline old\n" > "$T/c/staleb.conf"
printf "default 1\nentry Prod\n$ENTRY\nentry Third\nkernel /osum.mb\n\nentry Late (update)\nkernel /osum-b.mb\n" > "$T/c/badb.conf"
printf "default 1\n\nentry Prod\nkernel /EFI/prod/osum.mb\ncmdline a\n" > "$T/c/otherpath.conf"
printf "default 3\n\nentry Prod\n$ENTRY" > "$T/c/def3.conf"
printf "default 1\n\nentry\n$ENTRY" > "$T/c/sub.conf"
printf "timeout 5\n" > "$T/c/noentry.conf"
printf "timeout 5\ndefault 1\n\nentry Prod\nkernel /EFI/prod/osum.mb\ncmdline a\n\nentry Other\nkernel /osum.mb\n" > "$T/c/espdir.conf"
printf "default 1\n\nentry Prod\nkernel /EFI/prod/osum.mb\ncmdline a\n\nentry Prod (update)\nkernel /EFI/prod/osum-b.mb\ncmdline a\n\nentry Other\nkernel /osum.mb\n" > "$T/c/espdirb.conf"
printf "default 1\n\nentry Prod\nkernel /EFI/prod/osum.mb\n\nentry Other\nkernel /EFI/zzz/osum-b.mb\n" > "$T/c/espdirx.conf"
HDR='menu hidden\nkeywait 300\nlogo /osboot.logo\n'
cp tools/bootconf/hp-limine.conf "$T/c/mig_hp.conf"
printf '\n/Windows Boot Manager\n    protocol: efi_chainload\n    path: boot():/EFI/Microsoft/Boot/bootmgfw.efi\n' >> "$T/c/mig_hp.conf"
printf "${HDR}limine first\n" > "$T/c/mig_hp.old"
printf "timeout: 5\ndefault_entry: 2\n\n/Prod\n    protocol: multiboot1\n    path: boot():/EFI/prod/osum.mb\n    cmdline: a b\n\n/Prod (update)\n    protocol: multiboot1\n    path: boot():/EFI/prod/osum-b.mb\n    cmdline: a b\n" > "$T/c/mig_armed.conf"
printf "$HDR" > "$T/c/mig_armed.old"
printf "/Prod\n    protocol: multiboot1\n    path: boot():/osum.mb\n" > "$T/c/mig_noold.conf"
printf "timeout: 0\r\ndefault_entry: 9\r\n\r\n/Prod\r\n    protocol: multiboot1\r\n    path: boot():/osum.mb\r\n    module_path: boot():/root.img\r\n    cmdline: x y\r\n" > "$T/c/mig_range.conf"
printf "timeout 9\ndefault 3\nlimine first\nresolution 1024x768\nbootanim spinner\nentry Stale\nkernel /missing.mb\n" > "$T/c/mig_range.old"
printf "timeout: 5\ndefault_entry: 1\n\n/Prod\n    protocol: multiboot1\n    path: boot():/osum.mb\n" > "$T/c/mig_done.conf"
printf "timeout 5\ndefault 1\nmenu hidden\n\nentry Prod\nkernel /osum.mb\n" > "$T/c/mig_done.old"
printf "timeout: 5\n\n/Windows\n    protocol: efi_chainload\n    path: boot():/EFI/Microsoft/Boot/bootmgfw.efi\n" > "$T/c/mig_nomb.conf"
cp tools/bootconf/hp-osboot.cfg "$T/c/hp.conf"
python3 - "$T/c" <<'PY'
import sys
d = sys.argv[1]
t = open(d + "/hp.conf", encoding="latin1").read()
open(d + "/hp2.conf", "w", encoding="latin1").write(t + "\nentry Spare\nkernel /osum.mb\n")
PY
CASES="single nodef dual crlf noeol hasb staleb badb otherpath def3 sub noentry espdir espdirb espdirx hp hp2 mig_hp mig_armed mig_noold mig_range mig_nomb mig_done"
FILES=(); for c in $CASES; do FILES+=("/t/$c.conf=$T/c/$c.conf"); [ -f "$T/c/$c.old" ] && FILES+=("/t/$c.old=$T/c/$c.old"); done
: > "$T/o.all"
ACC=tcg; [ -e /dev/kvm ] && ACC=kvm
group=0
set -- $CASES
while [ $# -gt 0 ]; do
    group=$((group+1))
    : > "$T/s.sh"
    for c in "${@:1:3}"; do
        tool=bootconftest; args="/t/$c.conf /t/$c.out"
        case $c in mig_*) tool=bootmigratetest; args="/t/$c.conf /t/$c.old /t/$c.out";; esac
        printf 'echo ==%s==\n%s %s\nshasum /t/%s.out\n' "$c" "$tool" "$args" "$c" >> "$T/s.sh"
    done
    printf "echo ==END$group==\necho pad\necho pad\necho pad\n" >> "$T/s.sh"
    if [ $# -gt 3 ]; then shift 3; else set --; fi
    bash tools/mkfsfi/mkfs.sh build "$T/d.img" 20000 /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ \
        /bin/sh=$T/bin/sh.elf /bin/bootconftest=$T/bin/bootconftest.elf /bin/bootmigratetest=$T/bin/bootmigratetest.elf /bin/shasum=$T/bin/shasum.elf /bin/cat=$T/bin/cat.elf /bin/echo=$T/bin/echo.elf \
        "${FILES[@]}" "/t/s.sh=$T/s.sh" > "$T/mkfs.txt" 2>&1 || tail -3 "$T/mkfs.txt"
    timeout 300 qemu-system-x86_64 -accel "$ACC" -smp 1 -kernel "$T/k0.img" -m 512 \
        -append "osum vfs nokbd script=sh /t/s.sh;exit" \
        -serial "file:$T/o$group.txt" -display none -no-reboot \
        -drive "file=$T/d.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
    cat "$T/o$group.txt" >> "$T/o.all"
done
cp "$T/o.all" "$T/o.txt"
tr -cd '\11\12\15\40-\176' < "$T/o.txt" | tr -d '\r' > "$T/o.klar"
cp "$T/o.klar" "${BOOTCONF_OUT:-/dev/null}" 2>/dev/null
nxt() { local seen=0 r=""; for c in $CASES END1 END2 END3 END4 END5 END6 END7 END8 END9 END10; do [ $seen = 1 ] && { r=$c; break; }; [ "$c" = "$1" ] && seen=1; done; echo "$r"; }
for c in $CASES; do
    n=$(nxt $c)
    awk -v a="==$c==" -v b="==$n==" 'index($0,a)==1{f=1;next} index($0,b)==1{f=0} f' "$T/o.klar" > "$T/p.$c"
    case $c in
        mig_*) st=$(python3 tools/bootconf/migrate_reference.py "$T/c/$c.conf" "$T/c/$c.old" "$T/c/$c.ref");;
        *) st=$(python3 tools/bootconf/reference.py "$T/c/$c.conf" "$T/c/$c.ref");;
    esac
    got=$(sed -n 's/^status=\([0-9]*\) .*/\1/p' "$T/p.$c" | head -1)
    if [ "$got" = "$st" ]; then ok "$c: status $st"; else bad "$c: status got '$got' want '$st'"; fi
    case $c in mig_*)
        if [ -f "$T/c/$c.old" ] && ! grep -q '^limine ' "$T/c/$c.old" && grep -q '^entry ' "$T/c/$c.old"; then wn=0; else wn=1; fi
        gn=$(sed -n 's/.* needed=\([0-9]*\) len=.*/\1/p' "$T/p.$c" | head -1)
        [ "$gn" = "$wn" ] && ok "$c: migration needed=$wn" || bad "$c: migration needed got '$gn' want '$wn'";;
    esac
    if [ "$st" = 0 ]; then
        want=$(sha256sum < "$T/c/$c.ref" | cut -d' ' -f1)
        grep -q "${want:0:24}" "$T/p.$c" && ok "$c: output equals the reference byte for byte" || bad "$c: output differs from the reference"
    else
        grep -q '^shasum: ' "$T/p.$c" || grep -qi 'cannot\|no such' "$T/p.$c" && ok "$c: no output file written" || bad "$c: output file exists after refusal"
    fi
done
python3 - "$T/c/hp.conf" "$T/c/hp.ref" <<'PY' && ok "hp layout: every other entry byte-identical (entries 2..N and header)" || bad "hp layout: other bytes changed"
import re, sys
orig = open(sys.argv[1], encoding="latin1").read()
new = open(sys.argv[2], encoding="latin1").read()
def blocks(t):
    parts = re.split(r"(?m)^(?=entry )", t)
    return parts
ob, nb = blocks(orig), blocks(new)
assert len(nb) == len(ob) + 1
assert ob[0].replace("default 1", "default 2") == nb[0]
assert ob[1] == nb[1]
assert "(update)" in nb[2] and "kernel /osum-b.mb" in nb[2] and "module /root.img" in nb[2]
assert ob[2:] == nb[3:]
PY
python3 - "$T/c/staleb.conf" "$T/c/staleb.ref" <<'PY' && ok "stale entry B: rebuilt from entry A (safeauto kept), entry 3 untouched" || bad "stale entry B kept its old boot words"
import re, sys
orig = open(sys.argv[1], encoding="latin1").read()
new = open(sys.argv[2], encoding="latin1").read()
nb = re.split(r"(?m)^(?=entry )", new)
ob = re.split(r"(?m)^(?=entry )", orig)
assert len(nb) == len(ob) == 4
assert "cmdline a safeauto" in nb[2] and "cmdline old" not in nb[2]
assert "(update)" in nb[2] and "kernel /EFI/prod/osum-b.mb" in nb[2]
assert nb[3] == ob[3] and nb[1] == ob[1]
PY
grep -aiqE 'panic|kernel fault|page fault|exception' "$T/o.klar" && bad "fault on the serial line" || ok "0 faults"
grep -aq '^kernel: done' "$T/o.klar" && ok "the kernel finished" || bad "kernel did not finish"
echo "BOOTCONF: $pass passed, $fail failed"
[ "$fail" = 0 ]
