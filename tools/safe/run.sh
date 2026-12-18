#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/safe/run.sh -- W-SAFE2 gate: safe mode word, boot-state fallback (CMOS), loop guard, panic-N.txt, /proc/safe.
#
#   /root/jarvis/bin/heavy bash tools/safe/run.sh
#
# A  `safe` strips network / driver words (e1000 attached: no net lines); counter-proof `nosafefilter` brings the lines back.
# B  `safeauto` + forced kernel panic + `crashrestart`: ONE QEMU process reboots; boot 2 reports "previous boot did not finish"
#    and runs in safe mode, boot 4 (3 failed boots) gives up without reset; /var/jarvis/panic-N.txt on the disk.
# C  a GPU crumb (intelgpu words) strips the intelgpu words on boot 2.
# D  graded filter with a GPU crumb and network + jarvis words: boot 2 filter=gpu keeps them, boot 3 filter=full keeps only the remote
#    words, boot 4 strips them too; /proc/safe lists the stripped words and the reason.
# B2 counter-proof: same command line without `safeauto` -> no fallback line, no loop guard.
# C  fallback boots strip `intelgpu*` words and /proc/safe shows `crumb=<step>` of the failed boot;
#    counter-proofs `nosafefilter` and no intelgpu words.
# The desktop part (good-boot mark, hang watchdog, no false positive) is tools/safe/desktop.sh.
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="$(pwd)/lib"
. tools/lib/firnenv.sh
TMPD=$(mktemp -d)
trap 'rm -rf "$TMPD"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
num() { if [ "$2" -"$3" "$4" ] 2>/dev/null; then ok "$1: $2"; else bad "$1: $2 (want $3 $4)"; fi; }
ACCEL=""
if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then ACCEL="-accel kvm -cpu host"; fi
K0=${SAFE_KERNEL:-}
if [ -z "$K0" ]; then
    bash tools/build-kernel.sh "$TMPD/k0.mb" > "$TMPD/build.log" 2>&1 || { bad "kernel build"; tail -5 "$TMPD/build.log"; exit 1; }
    K0="$TMPD/k0.mb"
fi
ULD=kernel/user/user.ld
as --64 -o "$TMPD/crt.o" kernel/user/crt.s || bad "crt.s"
PROGS="sh ls cat echo krach"
quelle() { case $1 in krach) echo noise ;; *) echo "$1" ;; esac; }
for p in $PROGS; do
    q=$(quelle "$p")
    "$FIRNC" "kernel/user/$q.fi" -o "$TMPD/$p.o" > "$TMPD/e$p" 2>&1 || { bad "$q.fi compile"; head -5 "$TMPD/e$p"; }
    ld -T "$ULD" --defsym=USER_ENTRY="_F0.u_start" -o "$TMPD/$p.elf" "$TMPD/crt.o" "$TMPD/$p.o" 2>/dev/null || bad "$p link"
done
SPEC="/bin/"
for p in $PROGS; do SPEC="$SPEC /bin/$p=$TMPD/$p.elf"; done
mkdisk() { bash tools/mkfsfi/mkfs.sh build "$1" 4096 $SPEC /proc/ /dev/ /mnt/ /var/ /var/crash/ > "$TMPD/mkfs.txt" 2>&1 || { bad "mkfs $1"; head -3 "$TMPD/mkfs.txt"; }; }
BASE="osum nokbd vfs"

run() { # <serial> <seconds> <disk> <cmdline> [qemu args...]
    local ser=$1 secs=$2 disk=$3 cl=$4
    shift 4
    rm -f "$ser"
    timeout "$secs" qemu-system-x86_64 $ACCEL -kernel "$K0" -m 256 -append "$cl" -serial "file:$ser" -display none \
        -drive "file=$disk,format=raw,if=ide,index=0" "$@" -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
}
runq() { run "$@" -no-reboot; }

echo "== A. safe word strips network / driver words =="
mkdisk "$TMPD/dA.img"
NETW="nic nip=10.0.2.15/24 nsvc=0 nwait=0 dhcp"
NETDEV="-netdev user,id=n0 -device e1000,netdev=n0"
runq "$TMPD/a0.txt" 120 "$TMPD/dA.img" "$BASE $NETW script=cat /proc/safe;exit" $NETDEV
runq "$TMPD/a1.txt" 120 "$TMPD/dA.img" "$BASE safe pcil1ss $NETW script=cat /proc/safe;exit" $NETDEV
runq "$TMPD/a2.txt" 120 "$TMPD/dA.img" "$BASE safe nosafefilter pcil1ss $NETW script=cat /proc/safe;exit" $NETDEV
nl() { grep -a -v '^stripped=' "$1" | grep -aciE '(^|[^0-9a-z_])e1000([^0-9a-z_]|$)|netsvc|dhcp'; }
n0=$(nl "$TMPD/a0.txt"); n1=$(nl "$TMPD/a1.txt"); n2=$(nl "$TMPD/a2.txt")
num "A baseline: network lines present" "$n0" gt 0
num "A safe: network lines" "$n1" eq 0
num "A counter-proof nosafefilter: network lines back" "$n2" gt 0
grep -a '^stripped=' "$TMPD/a1.txt" | grep -aq pcil1ss && ok "A safe strips the PCIe substate word pcil1ss" || bad "A safe left pcil1ss on the command line"
grep -a '^stripped=' "$TMPD/a2.txt" | grep -aq pcil1ss && bad "A counter-proof nosafefilter: pcil1ss stripped anyway" || ok "A counter-proof nosafefilter keeps pcil1ss"
grep -aq '^safe=1' "$TMPD/a1.txt" && ok "A /proc/safe says safe=1" || bad "A /proc/safe safe=1 missing"
grep -aq '^safe=0' "$TMPD/a0.txt" && ok "A baseline /proc/safe says safe=0" || bad "A baseline /proc/safe safe=0 missing"
grep -aq 'safe: SAFE MODE (command line)' "$TMPD/a1.txt" && ok "A SAFE MODE line on serial" || bad "A SAFE MODE line missing"
if [ -n "${SAFE_OUT:-}" ]; then mkdir -p "$SAFE_OUT"; cp "$TMPD"/a?.txt "$SAFE_OUT/" 2>/dev/null; fi

echo "== B. forced panic chain in ONE qemu: fallback, filter, loop guard =="
mkdisk "$TMPD/dB.img"
PANIC="krach safeauto crashrestart script=krach kern;exit"
run "$TMPD/b.txt" 170 "$TMPD/dB.img" "$BASE $NETW $PANIC" $NETDEV
nb=$(grep -ac 'safe: previous boot did not finish' "$TMPD/b.txt")
num "B boots that saw a failed predecessor" "$nb" ge 3
nf=$(grep -ac 'safe: SAFE MODE (automatic fallback)' "$TMPD/b.txt")
num "B automatic fallback boots" "$nf" ge 3
grep -aq 'safe: previous boot did not finish, fails so far 1' "$TMPD/b.txt" && ok "B boot 2: fails so far 1" || bad "B fails=1 line missing"
grep -aq 'safe: previous boot did not finish, fails so far 3' "$TMPD/b.txt" && ok "B boot 4: fails so far 3" || bad "B fails=3 line missing"
ng=$(grep -ac '^\*\*\* no reset: failed boots in a row' "$TMPD/b.txt")
num "B loop guard: gave up without reset" "$ng" ge 1
nr=$(grep -ac '^\*\*\* reset in 20 s' "$TMPD/b.txt")
num "B resets before giving up (max 3)" "$nr" eq 3
nex=$(grep -ac '^\*\*\* EXCEPTION' "$TMPD/b.txt")
num "B panics" "$nex" eq 4
# net lines of the Nth fallback boot (a boot starts at its "previous boot did not finish" line)
# (`^safe:` = the serial copy; the klog dump of a panic repeats the line with a prefix. `stripped=` names words, it is no driver line.)
netseg() { awk -v want="$2" '/^safe: previous boot did not finish/{s++} s==want&&!/^stripped=/&&/(^|[^0-9a-zA-Z_])e1000([^0-9a-zA-Z_]|$)|netsvc|dhcp/{n++} END{print n+0}' "$1"; }
num "B boot 2 (no crumb, first failure): minimal remote way keeps the network lines" "$(netseg "$TMPD/b.txt" 1)" gt 0
num "B boot 3 (second failure in a row): network lines" "$(netseg "$TMPD/b.txt" 2)" eq 0
num "B boot 4 (third failure): network lines" "$(netseg "$TMPD/b.txt" 3)" eq 0
if [ -n "${SAFE_OUT:-}" ]; then cp "$TMPD/b.txt" "$SAFE_OUT/" 2>/dev/null; fi
runq "$TMPD/b2.txt" 90 "$TMPD/dB.img" "$BASE script=ls /var/jarvis;cat /var/jarvis/panic-1.txt;exit"
grep -aq 'panic-1.txt' "$TMPD/b2.txt" && ok "B /var/jarvis/panic-1.txt on the disk" || bad "B panic-1.txt missing"
grep -aq 'panic-4.txt' "$TMPD/b2.txt" && ok "B /var/jarvis/panic-4.txt on the disk" || bad "B panic-4.txt missing"
grep -aq 'CRASH REPORT' "$TMPD/b2.txt" && ok "B panic-1.txt holds the report" || bad "B report text missing"
grep -aq 'safe-state: fails=' "$TMPD/b2.txt" && ok "B panic-1.txt carries the safe-state line" || bad "B safe-state line missing"
if [ -n "${SAFE_OUT:-}" ]; then cp "$TMPD/b2.txt" "$SAFE_OUT/" 2>/dev/null; fi

echo "== B2. counter-proof: no safeauto -> no fallback, no loop guard =="
mkdisk "$TMPD/dB2.img"
run "$TMPD/c.txt" 75 "$TMPD/dB2.img" "$BASE $NETW krach crashrestart script=krach kern;exit" $NETDEV
num "B2 safe lines without safeauto" "$(grep -ac '^safe: ' "$TMPD/c.txt")" eq 0
num "B2 panics happened (reset loop)" "$(grep -ac '^\*\*\* EXCEPTION' "$TMPD/c.txt")" ge 2
num "B2 no loop guard without safeauto" "$(grep -ac 'no reset: failed boots' "$TMPD/c.txt")" eq 0
if [ -n "${SAFE_OUT:-}" ]; then cp "$TMPD/c.txt" "$SAFE_OUT/" 2>/dev/null; fi
echo "== C. safe fallback strips intelgpu words; /proc/safe shows the crumb of the failed boot =="
# `intelgpu` makes igcrumb.step(S_BIND = 1) run in boot 1 even without an Intel GPU (QEMU); krach panics and crashrestart
# resets into the fallback boot, which must report crumb=1 and show the intelgpu words switched off.
GPUW="intelgpu intelgpuback"
CHAIN="script=cat /proc/safe;cat /proc/bootwords;krach kern;exit"
CRASH="krach crashrestart $CHAIN"
mkdisk "$TMPD/dC.img"; mkdisk "$TMPD/dC2.img"; mkdisk "$TMPD/dC3.img"
run "$TMPD/c1.txt" 170 "$TMPD/dC.img" "$BASE safeauto $GPUW $CRASH" &
run "$TMPD/c2.txt" 170 "$TMPD/dC2.img" "$BASE safeauto nosafefilter $GPUW $CRASH" &
run "$TMPD/c3.txt" 170 "$TMPD/dC3.img" "$BASE safeauto $CRASH" &
wait
gpu_on()  { grep -aEc "^$2 .* now=on " "$1"; }
gpu_off() { grep -aEc "^$2 .* now=off " "$1"; }
num "C boot 1 runs intelgpuback" "$(gpu_on "$TMPD/c1.txt" intelgpuback)" eq 1
num "C fallback boots strip intelgpuback" "$(gpu_off "$TMPD/c1.txt" intelgpuback)" ge 2
num "C fallback boots strip intelgpu" "$(gpu_off "$TMPD/c1.txt" intelgpu)" ge 2
num "C boot 1 shows crumb=0" "$(grep -ac '^crumb=0' "$TMPD/c1.txt")" ge 1
num "C fallback boot reports crumb=1 (bind step of the failed boot)" "$(grep -ac '^crumb=1$' "$TMPD/c1.txt")" eq 1
num "C no other crumb value" "$(grep -aEc '^crumb=([2-9]|[1-9][0-9])' "$TMPD/c1.txt")" eq 0
num "C counter-proof nosafefilter: intelgpuback stays on in every boot" "$(gpu_on "$TMPD/c2.txt" intelgpuback)" ge 3
num "C counter-proof nosafefilter: never off" "$(gpu_off "$TMPD/c2.txt" intelgpuback)" eq 0
num "C counter-proof nosafefilter: every fallback boot reports crumb=1" "$(grep -ac '^crumb=1$' "$TMPD/c2.txt")" ge 2
num "C counter-proof without intelgpu words: no crumb reported" "$(grep -aEc '^crumb=[1-9]' "$TMPD/c3.txt")" eq 0
num "C counter-proof without intelgpu words: crumb=0 in every boot" "$(grep -ac '^crumb=0' "$TMPD/c3.txt")" ge 3
echo "== D. graded safe filter: GPU crumb keeps the remote way, repeated failure strips it step by step =="
# Same chain as C, now with network + bridge words on the command line. Boot 1 (crumb 1) -> boot 2 filter=gpu; boot 3 filter=full with
# the remote words kept; boot 4 filter=full without them. `jarvis` and `iwlboot` are only looked at in /proc/safe (QEMU has no bridge or iwl).
REMOTEW="jarvis iwlboot"
mkdisk "$TMPD/dD.img"; mkdisk "$TMPD/dD2.img"
run "$TMPD/d1.txt" 170 "$TMPD/dD.img" "$BASE safeauto $GPUW $NETW $REMOTEW $CRASH" $NETDEV &
run "$TMPD/d2.txt" 170 "$TMPD/dD2.img" "$BASE safeauto nosafefilter $GPUW $NETW $REMOTEW $CRASH" $NETDEV &
wait
nth() { grep -a "^$2=" "$1" | sed -n "$3p" | tr -d '\r'; }
f2=$(nth "$TMPD/d1.txt" stripped 2); f2=${f2#stripped=}
f3=$(nth "$TMPD/d1.txt" stripped 3); f3=${f3#stripped=}
f4=$(nth "$TMPD/d1.txt" stripped 4); f4=${f4#stripped=}
[ "$(nth "$TMPD/d1.txt" filter 1)" = "filter=none" ] && ok "D boot 1 reports filter=none" || bad "D boot 1 filter: $(nth "$TMPD/d1.txt" filter 1)"
[ "$(nth "$TMPD/d1.txt" filter 2)" = "filter=gpu" ] && ok "D boot 2 (GPU crumb) filter=gpu" || bad "D boot 2 filter: $(nth "$TMPD/d1.txt" filter 2)"
[ "$(nth "$TMPD/d1.txt" why 2)" = "why=gpu-crumb" ] && ok "D boot 2 why=gpu-crumb" || bad "D boot 2 why: $(nth "$TMPD/d1.txt" why 2)"
case " $f2 " in *" intelgpu "*) ok "D boot 2 strips the GPU words";; *) bad "D boot 2 stripped: $f2";; esac
case " $f2 " in *" nic "*|*" dhcp "*|*" jarvis "*|*" iwlboot "*) bad "D boot 2 stripped network/bridge words: $f2";; *) ok "D boot 2 keeps nic, dhcp, jarvis, iwlboot";; esac
num "D boot 2 keeps the network lines" "$(netseg "$TMPD/d1.txt" 1)" gt 0
[ "$(nth "$TMPD/d1.txt" filter 3)" = "filter=full" ] && [ "$(nth "$TMPD/d1.txt" remote 3)" = "remote=1" ] && ok "D boot 3 filter=full remote=1" || bad "D boot 3: $(nth "$TMPD/d1.txt" filter 3) $(nth "$TMPD/d1.txt" remote 3)"
[ "$(nth "$TMPD/d1.txt" why 3)" = "why=repeat-failure" ] && ok "D boot 3 why=repeat-failure" || bad "D boot 3 why: $(nth "$TMPD/d1.txt" why 3)"
case " $f3 " in *" nic "*|*" dhcp "*|*" jarvis "*|*" iwlboot "*) bad "D boot 3 stripped remote words: $f3";; *) ok "D boot 3 keeps the remote words";; esac
[ "$(nth "$TMPD/d1.txt" filter 4)" = "filter=full" ] && [ "$(nth "$TMPD/d1.txt" remote 4)" = "remote=0" ] && ok "D boot 4 filter=full remote=0" || bad "D boot 4: $(nth "$TMPD/d1.txt" filter 4) $(nth "$TMPD/d1.txt" remote 4)"
case " $f4 " in *" nic "*) case " $f4 " in *" jarvis "*) ok "D boot 4 strips the remote words";; *) bad "D boot 4 stripped: $f4";; esac;; *) bad "D boot 4 stripped: $f4";; esac
num "D boot 3 network lines (kept)" "$(netseg "$TMPD/d1.txt" 2)" gt 0
num "D boot 4 network lines" "$(netseg "$TMPD/d1.txt" 3)" eq 0
num "D counter-proof nosafefilter: nothing stripped in any boot" "$(grep -aEc '^stripped=.+' "$TMPD/d2.txt")" eq 0
num "D counter-proof nosafefilter: network lines stay in boot 4" "$(netseg "$TMPD/d2.txt" 3)" gt 0
if [ -n "${SAFE_OUT:-}" ]; then cp "$TMPD"/d?.txt "$SAFE_OUT/" 2>/dev/null; fi
echo; echo "SAFE: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
