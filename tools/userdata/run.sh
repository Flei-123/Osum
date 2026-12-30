#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/userdata/run.sh -- every place a signed-in person saves to works under the directory-rights check.
#
#   /root/jarvis/bin/heavy bash tools/userdata/run.sh [<outdir>]
#
# Boots the eh6 disk headless and runs kernel/user/udprobe.fi four times: the sign-in move of old data, one
# save through every store as uid 1000, the attack on /etc/pin and the counter-proof (the old system path
# must still be refused and logged, or the "no refusal" line would prove nothing). Normal use (up to the first `done`
# after the saves) must hold no `dirperm: refused` line, and no line may read `udprobe: FAIL`.
set -uo pipefail
cd "$(dirname "$0")/../.."
ROOT=$PWD
. tools/lib/summary.sh
summary_begin USERDATA
OUT=${1:-}
if [ -z "$OUT" ]; then OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT; fi
mkdir -p "$OUT/guest"
cat > "$OUT/run.sh" <<'GUEST'
orientbus serve &
settingsd serve &
vaultd &
sleep 3
udprobe migrate
udprobe
echo userdata-normal-use-ends
udprobe pin
udprobe old
GUEST

EH_ETC_EXTRA="/t/" DESIGNBUILD="${DESIGNBUILD:-$OUT/build}" bash tools/design/eh6.sh "$OUT/guest" nurbau=ja \
    moreprogs="udprobe orientbus settingsd vaultd glogin" xfile=/t/run.sh="$OUT/run.sh" > "$OUT/build.log" 2>&1 \
    || { tail -20 "$OUT/build.log"; echo "FAIL the image does not build"; exit 1; }

ACC=()
[ -r /dev/kvm ] && [ -w /dev/kvm ] && ACC=(-accel kvm -cpu host)
timeout 300 qemu-system-x86_64 "${ACC[@]}" -kernel "${DESIGNBUILD:-$OUT/build}/k0.mb" -m 512 \
    -append "osum vfs nokbd nosched noproc nofs noring3 murun script=sh /t/run.sh" \
    -serial "file:$OUT/serial.txt" -display none -no-reboot \
    -drive "file=$OUT/guest/disk.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$OUT/qemu.log" 2>&1

pass=0; fail=0
ok()  { pass=$((pass+1)); echo "OK   $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
done_count=$(grep -ac '^udprobe: done' "$OUT/serial.txt")
[ "$done_count" = 4 ] && ok "all four probe runs ended" || bad "$done_count of 4 probe runs ended"
normal=$(sed '/^userdata-normal-use-ends/q' "$OUT/serial.txt" | grep -a 'dirperm: refused' | sort -u | tr '\n' ' ')
[ -z "$normal" ] && ok "no refusal in normal use" || bad "refusals in normal use: $normal"
grep -qa 'dirperm: refused uid=1000 path=/etc/contacts' "$OUT/serial.txt" && ok "counter-proof: the old path is refused and logged" || bad "counter-proof: the old path was not refused"
while read -r _ state name; do
    case "$state" in ok) ok "saved: $name" ;; FAIL) bad "not saved: $name" ;; esac
done < <(grep -a '^udprobe: ' "$OUT/serial.txt" | tr -d '\r')
summary_emit "$pass" "$fail"
