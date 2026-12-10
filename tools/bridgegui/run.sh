#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/bridgegui/run.sh -- r1273 gate: the JARVIS bridge window (/bin/bridgegui) and the jarvisd control channel.
#
#   /root/jarvis/bin/heavy bash tools/bridgegui/run.sh
#
# Part A, guest shell (no display): `bridgegui status` reads the bridge files and prints the state
#   - fixtures present -> online, paired-waiting, rights from permissions.conf, server name, last log line
#   - COUNTER-PROBES: link offline -> online=0; /etc/jarvis/bridge.off -> paused=1; no files at all -> everything off
#   - `bridgegui send off|disconnect` writes the verb to /var/jarvis/control (jarvisd consumes it)
# Part B, audit machine with a display: the window opens (ready line, state line, controls) and does not crash.
# Static: locale keys exist once in de + en; the package ships bridgegui; jarvisd has the control hooks.
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="${FIRNLIB:-$(pwd)/lib}"
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is there and should not be" || ok "$3"; }
part() { awk -v a="==$2==" -v b="==$3==" 'index($0,a){f=1;next} index($0,b){f=0} f' "$1"; }
TMPD=$(mktemp -d); W=$(mktemp -d); trap 'rm -rf "$TMPD" "$W"' EXIT
: "${OSUM_QEMU_ACCEL:=tcg}"
[ -e /dev/kvm ] && [ "$OSUM_QEMU_ACCEL" = tcg ] && OSUM_QEMU_ACCEL=kvm
. tools/lib/firnenv.sh
KEYS="title status online offline paused last none rights r.cmd r.shot r.input r.dev yes no server pairing unpaired paired confirm expires disconnect switchoff switchon repair repair.ask"
for l in de en; do
    miss=0
    for k in $KEYS; do
        n=$(grep -c "^bridge\.$k = " locale/$l/messages)
        [ "$n" = 1 ] || { miss=$((miss+1)); echo "    key bridge.$k: $n entries in $l"; }
    done
    [ "$miss" = 0 ] && ok "locale $l: every bridge key exactly once" || bad "locale $l: $miss bridge keys missing or duplicated"
done
grep -q 'jarvisd) echo "jarvisctl bridgegui"' tools/usbimg/presets.sh && ok "jarvisd package builds bridgegui" || bad "presets.sh"
grep -q 'bridgegui.elf' tools/usbimg/preinstall.sh && ok "preinstall ships bridgegui.elf" || bad "preinstall.sh"
grep -q 'jdcontrol.disconnect_requested' kernel/app/jarvisd/jdloop.fi && ok "session loop polls the control channel" || bad "jdloop hook"
grep -q 'jdcontrol.paused' kernel/app/jarvisd.fi && ok "main loop honours the bridge.off switch" || bad "jarvisd hook"
mkdir -p "$TMPD/bin"
PROGS="sh cat echo rm bridgegui"
if bash tools/sync/build.sh "$TMPD/bin" 0 $PROGS > "$TMPD/b.txt" 2>&1; then ok "programs build"; else bad "build"; head -20 "$TMPD/b.txt"; echo "BRIDGEGUI: $pass passed, $fail failed"; exit 1; fi
if ./tools/build-kernel.sh "$TMPD/k0.img" --stufe 0 > "$TMPD/k.txt" 2>&1; then ok "kernel builds"; else bad "kernel"; tail -5 "$TMPD/k.txt"; echo "BRIDGEGUI: $pass passed, $fail failed"; exit 1; fi
printf 'transport = https\nservername = bridge.example.test\ncommands = yes\nscreenshot = no\ninput = yes\ndevmode = no\n' > "$TMPD/permissions.conf"
printf 'pairing: waiting 4821 95\n' > "$TMPD/state"
printf 'online\n' > "$TMPD/link"
printf '2026-12-07 first entry\n2026-12-07 read /etc/hostname ok\n' > "$TMPD/jarvisd.log"
cat > "$TMPD/s.sh" <<'EOS'
echo ==FULL==
bridgegui status
echo ==OFFLINE==
echo offline > /var/jarvis/link
bridgegui status
echo ==PAUSED==
echo 1 > /etc/jarvis/bridge.off
bridgegui status
echo ==NONE==
rm /etc/jarvis/bridge.off
rm /var/jarvis/link
rm /var/jarvis/state
rm /etc/jarvis/permissions.conf
rm /var/log/jarvisd.log
bridgegui status
echo ==SEND==
bridgegui send off
cat /var/jarvis/control
bridgegui send disconnect
cat /var/jarvis/control
echo ==USE==
bridgegui frob
echo ==END==
EOS
bash tools/mkfsfi/mkfs.sh build "$TMPD/d.img" 20000 /lib/ \
    "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf" \
    /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /etc/jarvis/ /var/ /var/jarvis/ /var/log/ \
    $(for p in $PROGS; do echo "/bin/$p=$TMPD/bin/$p.elf"; done) \
    "/t/s.sh=$TMPD/s.sh" "/etc/jarvis/permissions.conf=$TMPD/permissions.conf" \
    "/var/jarvis/state=$TMPD/state" "/var/jarvis/link=$TMPD/link" "/var/log/jarvisd.log=$TMPD/jarvisd.log" \
    > "$TMPD/mkfs.txt" 2>&1 || tail -3 "$TMPD/mkfs.txt"
timeout 150 qemu-system-x86_64 -accel "$OSUM_QEMU_ACCEL" -smp 1 \
    -kernel "$TMPD/k0.img" -m 512 \
    -append "osum vfs nokbd script=sh /t/s.sh;exit" \
    -serial "file:$TMPD/o.txt" -display none -no-reboot \
    -drive "file=$TMPD/d.img,format=raw,if=ide,index=0" \
    -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1
tr -cd '\11\12\15\40-\176' < "$TMPD/o.txt" > "$TMPD/o.klar"
for s in "FULL OFFLINE" "OFFLINE PAUSED" "PAUSED NONE" "NONE SEND" "SEND USE" "USE END"; do set -- $s; part "$TMPD/o.klar" "$1" "$2" > "$TMPD/$1.txt"; done
has "$TMPD/FULL.txt" "bridgegui: state online=1 paused=0 pair=1 server=bridge.example.test" "fixtures: online, pairing waiting, server name"
has "$TMPD/FULL.txt" "bridgegui: rights 1010" "fixtures: rights commands+input allowed, screenshot+devmode blocked"
has "$TMPD/FULL.txt" "bridgegui: last 2026-12-07 read /etc/hostname ok" "fixtures: last log line"
has "$TMPD/OFFLINE.txt" "online=0 paused=0" "COUNTER-PROBE: link file says offline -> online=0"
has "$TMPD/PAUSED.txt" "online=0 paused=1" "COUNTER-PROBE: bridge.off -> paused=1, not online"
has "$TMPD/NONE.txt" "bridgegui: state online=0 paused=0 pair=0 server=" "COUNTER-PROBE: no files -> offline, unpaired"
has "$TMPD/NONE.txt" "bridgegui: rights 0000" "COUNTER-PROBE: no permissions.conf -> every right blocked"
hasnot "$TMPD/NONE.txt" "bridge.example.test" "COUNTER-PROBE: no server name without the file"
has "$TMPD/SEND.txt" "bridgegui: sent off" "send off reports"
has "$TMPD/SEND.txt" "disconnect" "control file holds the second verb"
has "$TMPD/USE.txt" "usage: bridgegui" "bad argument: usage text"
c=$(grep -acE 'CRASH|EXCEPTION' "$TMPD/o.klar" 2>/dev/null; true)
[ "$c" = 0 ] && ok "part A: no crash" || bad "part A: crash lines $c"
V="$W/gui"
printf 'transport = https\nservername = bridge.example.test\ncommands = yes\nscreenshot = no\ninput = yes\ndevmode = no\n' > "$W/permissions.conf"
printf 'warteauf "bridgegui: ready" || 240\nwarte 3\nfoto 00-bridge\n' > "$V.book"
AUDIT_DISK_BLOCKS=114688 DESIGNBUILD="$V-build" AUDIT_MKFS_EXTRA="/etc/ /etc/jarvis/ /var/ /var/jarvis/ /etc/jarvis/permissions.conf=$W/permissions.conf" \
    bash tools/design/audit.sh "$V" accel=kvm uitrace=yes halt=300 extra="wigapp=/bin/bridgegui" \
    progs="desktop taskbar settings launcher explorer edit sh echo ls cat theme bridgegui" drehbuch="$V.book" > "$V.log" 2>&1
S="$V/serial.txt"
has "$S" "bridgegui: ready" "part B: the window opened"
has "$S" "bridgegui: state online=0 paused=0 pair=0 server=bridge.example.test" "part B: the window shows the fixture state"
n=$(grep -a '^bridgegui: rect ' "$S" | wc -l)
[ "$n" -ge 3 ] && ok "part B: $n controls reported (>= 3 buttons)" || bad "part B: controls $n"
c=$(grep -acE 'CRASH|EXCEPTION' "$S" 2>/dev/null; true)
[ "$c" = 0 ] && ok "part B: no crash" || bad "part B: crash lines $c"
echo "BRIDGEGUI: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
