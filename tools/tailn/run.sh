#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/tailn/run.sh -- gate "tailn": `tail -N` (GNU short form) and `tail -n N` up to 64 lines.
# Counter-proof: the tail.fi from before the fix (88b2ededf^, pinned) reports `cannot open -40`.
# Usage: bash tools/tailn/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="$(pwd)/lib"
. tools/lib/firnenv.sh
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
ACCEL=""
if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then ACCEL="-accel kvm -cpu host"; fi
bash tools/build-kernel.sh "$TMPD/k.mb" > "$TMPD/build.log" 2>&1 || { bad "kernel build"; tail -5 "$TMPD/build.log"; exit 1; }
as --64 -o "$TMPD/crt.o" kernel/user/crt.s || bad "crt.s"
cp -r kernel/user "$TMPD/user"
git show 88b2ededf^:kernel/user/tail.fi > "$TMPD/user/oldtail.fi"
build_prog() { # <name> <source>
    "$FIRNC" "$2" -o "$TMPD/$1.o" > "$TMPD/e$1" 2>&1 || { bad "$1 compile"; head -5 "$TMPD/e$1"; }
    ld -T kernel/user/user.ld --defsym=USER_ENTRY="_F0.u_start" -o "$TMPD/$1.elf" "$TMPD/crt.o" "$TMPD/$1.o" 2>/dev/null || bad "$1 link"
}
for p in sh echo wc; do build_prog "$p" "kernel/user/$p.fi"; done
build_prog tail kernel/user/tail.fi
build_prog oldtail "$TMPD/user/oldtail.fi"
for i in $(seq 1 100); do echo "line$i"; done > "$TMPD/data.txt"
cat > "$TMPD/s.sh" <<'EOT'
echo ==NEW==
tail -3 /t/data.txt
tail -n 2 /t/data.txt
tail -40 /t/data.txt | wc -l
tail -64 /t/data.txt | wc -l
echo ==OLD==
oldtail -40 /t/data.txt
echo ==END==
exit
EOT
bash tools/mkfsfi/mkfs.sh build "$TMPD/disk.img" 4096 /bin/ /t/ \
    /bin/sh="$TMPD/sh.elf" /bin/echo="$TMPD/echo.elf" /bin/wc="$TMPD/wc.elf" /bin/tail="$TMPD/tail.elf" /bin/oldtail="$TMPD/oldtail.elf" \
    /t/data.txt="$TMPD/data.txt" /t/s.sh="$TMPD/s.sh" > "$TMPD/mkfs.txt" 2>&1 || bad "mkfs"
timeout 120 qemu-system-x86_64 $ACCEL -kernel "$TMPD/k.mb" -m 256 -append "osum nokbd vfs script=sh /t/s.sh" -serial "file:$TMPD/out.ser" \
    -display none -no-reboot -drive "file=$TMPD/disk.img,format=raw,if=none,id=nv" -device nvme,drive=nv,serial=tailn \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
tr -cd '\11\12\15\40-\176' < "$TMPD/out.ser" > "$TMPD/out.txt"
new=$(sed -n '/==NEW==/,/==OLD==/p' "$TMPD/out.txt")
grep -q '^line98$' <<<"$new" && grep -q '^line100$' <<<"$new" && ok "tail -3 prints the last three lines" || bad "tail -3"
grep -qx 'line99' <<<"$new" && ok "tail -n 2 still works" || bad "tail -n 2"
grep -Eq '^ *40( |$)' <<<"$new" && ok "tail -40 prints 40 lines" || bad "tail -40: $(grep -a -m3 'tail' <<<"$new" | tr '\n' '|')"
grep -Eq '^ *64( |$)' <<<"$new" && ok "tail -64 prints 64 lines" || bad "tail -64"
old=$(sed -n '/==OLD==/,/==END==/p' "$TMPD/out.txt")
grep -q 'cannot open -40' <<<"$old" && ok "counter-proof: tail from before the fix rejects -40" || bad "counter-proof: old tail did not fail"
echo "tailn: $pass ok, $fail fail"
[ "$fail" = 0 ]
