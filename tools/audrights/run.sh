#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/audrights/run.sh -- audio rights in the kernel mixer (QEMU HDA): AUDOPEN needs audio.play, a labelled app cannot change or feed another process's mixer slot. heavy bash tools/audrights/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
export FIRNLIB="$PWD/lib"
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
pass=0; fail=0
ok() { pass=$((pass+1)); echo "  ok   $1"; }
no() { fail=$((fail+1)); echo "  FAIL $1"; }
count() { grep -ac -- "$2" "$1"; }
part() { awk -v a="==$2==" -v b="==$3==" 'index($0,a){f=1;next} index($0,b){f=0} f' "$1"; }
mkdir -p "$D/bin" "$D/bd"
bash tools/sync/build.sh "$D/bin" 0 sh cat echo apprights > "$D/b.txt" 2>&1 && ok "apprights builds" || { no "apprights builds"; head -20 "$D/b.txt"; exit 1; }
if [ -n "${KERNEL:-}" ]; then
    K=$KERNEL
else
    K=$D/k0.img
    bash tools/build-kernel.sh "$K" --stufe 0 > "$D/k.txt" 2>&1 && ok "kernel builds" || { no "kernel builds"; tail -15 "$D/k.txt"; exit 1; }
fi
printf 'name=Player\ninfo=may play\nperm=audio.play\n' > "$D/bd/player.info"
printf 'name=Mute\ninfo=declares nothing\nperm=notify\n' > "$D/bd/mute.info"
cat > "$D/s1.sh" <<'EOS'
echo ==LOAD==
apprights load
echo ==DENY==
apprights try audopen player
apprights try slotown player
apprights try slotforeign player
apprights try audfor player
echo ==GRANT==
apprights set player audio.play
apprights try audopen player
apprights try slotown player
apprights try slotforeign player
apprights try audfor player
apprights try audborrow player
echo ==OTHER==
apprights try audopen mute
echo ==USER==
apprights try audopen -
apprights try slotown -
apprights try slotforeign -
echo ==END==
EOS
bash tools/mkfsfi/mkfs.sh build "$D/d.img" 20000 /lib/ "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf" \
    /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ /apps/ /apps/player.osp/ /apps/mute.osp/ \
    "/apps/player.osp/INFO=$D/bd/player.info" "/apps/mute.osp/INFO=$D/bd/mute.info" \
    $(for p in sh cat echo apprights; do echo "/bin/$p=$D/bin/$p.elf"; done) "/t/s1.sh=$D/s1.sh" > "$D/mkfs.txt" 2>&1 || tail -3 "$D/mkfs.txt"
ACC=tcg; [ -w /dev/kvm ] && ACC=kvm
timeout 300 qemu-system-x86_64 -accel "$ACC" -smp 1 -kernel "$K" -m 512 -append "osum vfs audio nosounds script=sh /t/s1.sh;exit" \
    -serial "file:$D/raw" -display none -no-reboot -drive "file=$D/d.img,format=raw,if=ide,index=0" \
    -audiodev "wav,id=snd0,path=$D/o.wav,out.frequency=48000,out.channels=2,out.format=s16" -device intel-hda -device hda-duplex,audiodev=snd0 \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
tr -cd '\11\12\15\40-\176' < "$D/raw" > "$D/o"
part "$D/o" DENY GRANT > "$D/deny"; part "$D/o" GRANT OTHER > "$D/grant"; part "$D/o" OTHER USER > "$D/other"; part "$D/o" USER END > "$D/user"
[ "$(count "$D/deny" 'try: DENIED')" = 4 ] && ok "no grant: AUDOPEN denied, own-slot, foreign-slot and on-behalf probes denied" || no "no grant: expected 4 DENIED, got $(count "$D/deny" 'try: DENIED')"
grep -aq 'foreign vol=100' "$D/deny" && ok "no grant: foreign slot volume untouched" || no "no grant: foreign slot volume"
[ "$(count "$D/grant" 'try: ALLOWED')" = 3 ] && ok "granted audio.play: open, own-slot volume and on-behalf open allowed" || no "granted: expected 3 ALLOWED, got $(count "$D/grant" 'try: ALLOWED')"
[ "$(count "$D/grant" 'try: DENIED')" = 2 ] && ok "granted audio.play: foreign slot volume and borrowing another pid denied" || no "granted: expected 2 DENIED, got $(count "$D/grant" 'try: DENIED')"
grep -aq 'try: owner child' "$D/grant" && ok "a stream opened on behalf of an app carries the app's pid" || no "on-behalf stream has another owner"
grep -aq 'foreign vol=100' "$D/grant" && ok "granted: foreign slot volume still 100" || no "granted: foreign slot volume changed"
grep -aq 'try: DENIED' "$D/other" && ok "app without the right (mute) cannot open a stream" || no "mute app opened a stream"
[ "$(count "$D/user" 'try: ALLOWED')" = 3 ] && ok "the person's own tools are never gated (3 x ALLOWED)" || no "unlabelled gated"
grep -aq 'foreign vol=20' "$D/user" && ok "unlabelled caller can change any slot (mixer UI keeps working)" || no "unlabelled slot change missing"
echo "AUDRIGHTS: $pass ok, $fail failed"
[ "$fail" -eq 0 ]
