#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   bash tools/edition/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$(pwd)
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' present" || ok "$3"; }
part() { awk -v a="==$2==" -v b="==$3==" 'index($0,a){f=1;next} index($0,b){f=0} f' "$1"; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
: "${OSUM_QEMU_ACCEL:=tcg}"
[ -e /dev/kvm ] && [ "$OSUM_QEMU_ACCEL" = tcg ] && OSUM_QEMU_ACCEL=kvm
. tools/lib/firnenv.sh

echo "== 1. profiles generated from editions/*.conf"
python3 -I tools/brand/editionprofile.py . "$T/ed" && ok "profiles generated" || bad "profile generation"
has "$T/ed/index" gaming "index lists gaming"
has "$T/ed/index" standard "index lists standard"
has "$T/ed/gaming/edition.conf" "product=$(python3 -I tools/lib/brand.py PRODUCT) Gaming" "gaming product derives from the default product"
hasnot "$T/ed/standard/edition.conf" "Gaming" "standard product has no suffix"
OSUM_BRAND_PRODUCT=ProbeOS python3 -I tools/brand/editionprofile.py . "$T/probe" && has "$T/probe/gaming/edition.conf" "product=ProbeOS Gaming" "brand override flows into every edition"
grep -q "^theme=studio" "$T/ed/gaming/edition.conf" && ! grep -q "^theme=studio" "$T/ed/standard/edition.conf" && ok "design differs: theme" || bad "design differs: theme"
printf 'id="bad"\n' > editions/zz-probe.conf
python3 -I tools/brand/editionprofile.py . "$T/neg" > /dev/null 2>&1 && bad "counter-proof: id/file name mismatch accepted" || ok "counter-proof: id/file name mismatch refused"
rm -f editions/zz-probe.conf

echo "== 2. guest: edition CLI, product name and design switch"
mkdir -p "$T/bin"
PROGS="sh cat echo wc edition sysinfo"
bash tools/sync/build.sh "$T/bin" 0 $PROGS > "$T/b.txt" 2>&1
for p in edition sysinfo; do [ -s "$T/bin/$p.elf" ] || { bad "program $p builds"; tail -5 "$T/b.txt"; }; done
./tools/build-kernel.sh "$T/k0.img" --stufe 0 > "$T/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel build"; tail -5 "$T/k.txt"; echo "EDITION: $pass passed, $fail failed"; exit 1; }
cat > "$T/s.sh" <<'EOS'
echo ==ACTIVE0==
edition
sysinfo
echo ==SHOW==
edition show gaming
edition show standard
edition show nothere
echo ==LIST==
edition list
echo ==SETBAD==
edition set nothere
echo ==ACTIVEBAD==
edition
echo ==SETGAMING==
edition set gaming
edition
cat /etc/edition
cat /etc/theme.conf
wc -c /etc/wallpaper
sysinfo
echo ==SETSTANDARD==
edition set standard
edition
cat /etc/theme.conf
wc -c /etc/wallpaper
sysinfo
echo ==END==
EOS
ARGS=()
for e in $(cat "$T/ed/index"); do ARGS+=("/etc/editions/$e/" "/etc/editions/$e/edition.conf=$T/ed/$e/edition.conf"); done
. tools/themebook/themefield.sh
THEME_DEFAULT="$T/theme.conf"
for key in scheme mode shape accent; do
    printf '%s=%s\n' "$key" "$(theme_field assets/themes/tageslicht.theme $key)"
done > "$THEME_DEFAULT"
WALL_DEFAULT=$(sed -n 's/^wallpaper=//p' "$T/ed/standard/edition.conf")
bash tools/mkfsfi/mkfs.sh build "$T/d.img" 40000 /lib/ \
    "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf" \
    /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ /etc/editions/ "/etc/editions/index=$T/ed/index" \
    /etc/wallpapers/ "/etc/wallpapers/nebula.wall=assets/wallpapers/nebula.wall" "/etc/wallpapers/$WALL_DEFAULT=assets/wallpapers/$WALL_DEFAULT" \
    "/etc/theme.conf=$THEME_DEFAULT" "/etc/wallpaper=assets/wallpapers/$WALL_DEFAULT" \
    "${ARGS[@]}" $(for p in $PROGS; do echo "/bin/$p=$T/bin/$p.elf"; done) \
    "/t/s.sh=$T/s.sh" > "$T/mkfs.txt" 2>&1 || tail -3 "$T/mkfs.txt"
timeout 300 qemu-system-x86_64 -accel "$OSUM_QEMU_ACCEL" -smp 1 -kernel "$T/k0.img" -m 512 \
    -append "osum vfs script=sh /t/s.sh;exit" -serial "file:$T/o.txt" -display none -no-reboot \
    -drive "file=$T/d.img,format=raw,if=ide,index=0" -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
tr -cd '\11\12\15\40-\176' < "$T/o.txt" > "$T/o.klar"
STD=$(python3 -I tools/lib/brand.py PRODUCT)
part "$T/o.klar" ACTIVE0 SHOW > "$T/a0.txt"
part "$T/o.klar" SHOW LIST > "$T/show.txt"
part "$T/o.klar" LIST SETBAD > "$T/list.txt"
part "$T/o.klar" SETBAD ACTIVEBAD > "$T/setbad.txt"
part "$T/o.klar" ACTIVEBAD SETGAMING > "$T/activebad.txt"
part "$T/o.klar" SETGAMING SETSTANDARD > "$T/gaming.txt"
part "$T/o.klar" SETSTANDARD END > "$T/standard.txt"
has "$T/a0.txt" "standard" "no /etc/edition: the active edition is standard"
has "$T/a0.txt" "$STD " "sysinfo header carries the standard product"
has "$T/show.txt" "gaming $STD Gaming" "edition show gaming prints its product"
has "$T/show.txt" "standard $STD" "edition show standard prints its product"
has "$T/show.txt" "edition: unknown" "edition show of an unknown id fails"
has "$T/list.txt" "gaming" "edition list names gaming"
has "$T/setbad.txt" "edition: unknown" "edition set of an unknown id is refused"
has "$T/activebad.txt" "standard" "counter-check: the refused set changed nothing"
has "$T/gaming.txt" "edition: ok" "edition set gaming succeeds"
has "$T/gaming.txt" "gaming" "active edition is now gaming"
has "$T/gaming.txt" "accent=0891b2" "theme.conf carries the gaming accent"
has "$T/gaming.txt" "mode=dark" "theme.conf carries the gaming mode"
has "$T/gaming.txt" "12 /etc/wallpaper" "wallpaper is the gaming recipe (12 bytes)"
has "$T/gaming.txt" "$STD Gaming " "sysinfo header carries the gaming product"
has "$T/standard.txt" "edition: ok" "edition set standard succeeds"
has "$T/standard.txt" "mode=light" "theme.conf is back to the standard mode"
has "$T/standard.txt" "$(stat -c %s "assets/wallpapers/$WALL_DEFAULT") /etc/wallpaper" "wallpaper is back to the standard picture"
hasnot "$T/standard.txt" "$STD Gaming " "sysinfo header is back to the standard product"
if [ "$fail" != 0 ]; then echo "--- guest output:"; tr -d '\r' < "$T/o.klar" | tail -80; fi
echo "EDITION: $pass passed, $fail failed"
[ "$fail" = 0 ]
