#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/s2idle/lid.sh -- lid close -> suspend-to-idle -> lid open, 10 cycles, firmware WITHOUT S3 but with a
# Surface-style LPS0 device (asl/pepd.asl: _HID INT33A1, PNP0D80 only in _CID).
# Usage: bash tools/s2idle/lid.sh   (S2IDLE_IMG=<osum.mb> skips the kernel build, S2LID_KEEP=<dir> keeps the logs)
# The whole product path: fake lid (tools/acpiev/asl/laptop.asl) closed from the guest with `powerd inject`,
# powerd sees the edge (lid_bat=sleep), standby wish, the window server loop calls sleepmode.suspend. The host
# opens the lid by writing the fake lid byte through the QEMU gdbstub (the monitor cannot write guest memory).
# QEMU raises no SCI for that byte, so `s2poll` keeps a slow tick during the sleep; the SCI itself is not measured.
# After the last wake DHCP and ping prove the NIC works again.
# The first boot opts in with `s2idleon`; the second boot has no sleep word: the default standby only turns the screen
# off (no suspend-to-idle) and the lid opening turns it back on.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh

CYCLES=10
FAKE_LID_ADDR=0x9f00
D=$(mktemp -d)
QPID=""
trap 'kill $QPID 2>/dev/null; rm -rf "$D"' EXIT
OK=0; FAIL=0
ok()  { OK=$((OK+1)); printf '  ok    %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL  %s\n' "$1"; }
chk() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1: want <$2> got <$3>"; fi; }

mkdir -p "$D/asl" "$D/bin"
cp tools/acpiev/asl/laptop.asl tools/s2idle/asl/pepd.asl "$D/asl/"
( cd "$D/asl" && iasl laptop.asl >/dev/null 2>&1 && iasl pepd.asl >/dev/null 2>&1 ) || { echo "iasl failed"; exit 1; }
bash tools/sync/build.sh "$D/bin" 0 sh echo sleep cat powerd dhcp ping > "$D/bin.txt" 2>&1 || { echo "user programs failed"; tail -5 "$D/bin.txt"; exit 1; }
if [ -n "${S2IDLE_IMG:-}" ]; then IMG=$S2IDLE_IMG; else
    IMG="$D/osum.mb"; ./tools/build-kernel.sh "$IMG" >/dev/null 2>&1 || { echo "kernel build failed"; exit 1; }
fi

cat > "$D/power.conf" <<'CONF'
lid_bat=sleep
lid_ac=sleep
standby_bat=0
standby_ac=0
CONF

# script cycles : guest script that closes the lid `cycles` times, then prints /proc/sleep
make_script() {
    local i
    printf 'echo ==BOOTSLEEP==\ncat /proc/sleep\necho ==BOOTEND==\npowerd &\nsleep -m 3000\n'
    for i in $(seq 1 "$1"); do printf 'echo ==CLOSE%s==\npowerd inject 0 77 1 0\nsleep -m 5000\n' "$i"; done
    printf 'echo ==NET==\ndhcp\nping -c 3 10.0.2.2\necho ==SLEEP==\ncat /proc/sleep\necho ==END==\n'
}

# disk name cycles
make_disk() {
    make_script "$2" > "$D/$1.sh"
    bash tools/mkfsfi/mkfs.sh build "$D/$1.img" 20000 /lib/ "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf" \
        /bin/ /etc/ /run/ /tmp/ /t/ /proc/ /dev/ /system/ /var/ "/etc/power.conf=$D/power.conf" \
        "/bin/sh=$D/bin/sh.elf" "/bin/echo=$D/bin/echo.elf" "/bin/sleep=$D/bin/sleep.elf" "/bin/cat=$D/bin/cat.elf" \
        "/bin/powerd=$D/bin/powerd.elf" "/bin/dhcp=$D/bin/dhcp.elf" "/bin/ping=$D/bin/ping.elf" \
        "/t/s.sh=$D/$1.sh" > "$D/$1.mkfs" 2>&1
}

log() { [ -f "$D/$1.txt" ] && tr -cd '\11\12\15\40-\176' < "$D/$1.txt" | tr -d '\r'; }
count() { log "$1" | grep -ac -- "$2"; }
wait_for() { # name pattern timeout_s
    local i; for i in $(seq 1 $(($3 * 5))); do
        [ "$(count "$1" "$2")" -ge 1 ] && return 0; sleep 0.2
    done; return 1
}
free_port() { python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])'; }

# Physical-memory mode: the byte is a guest physical address, whatever page table the vCPU runs on.
open_lid() {
    timeout 20 gdb -batch -nx -ex 'set architecture i386:x86-64' -ex "target remote 127.0.0.1:$GDB_PORT" \
        -ex 'maint packet Qqemu.PhyMemMode:1' -ex "set {unsigned char}$FAKE_LID_ADDR = 1" -ex detach >/dev/null 2>&1
}

# Firmware tables for start(): the fake lid by default, the real SL4 set in section 3.
TABLES=(-acpitable "file=$D/asl/laptop.aml" -acpitable "file=$D/asl/pepd.aml")
MEM_ARGS=(-m 512)
FW_VALUES=()   # loader devices that put firmware-initialised values into the table regions

# start name extra-words
start() {
    GDB_PORT=$(free_port)
    timeout 400 $QEMU_X86 -kernel "$IMG" "${MEM_ARGS[@]}" -smp 2 \
        -append "osum vfs bus gfx wm wig desk wmshell wmdauer wigapp=/bin/sh,/t/s.sh wighalt=300 r3alle nokbd acpiev evfake nic nip=169.254.10.1/16 nsvc=0 nwait=0 $2" \
        -global PIIX4_PM.disable_s3=1 "${TABLES[@]}" "${FW_VALUES[@]}" \
        -global isa-debugcon.iobase=0x402 -debugcon "file:$D/$1.dbg" -nic user,model=e1000 \
        -drive "file=$D/$1.img,format=raw,if=ide,index=0" -vga std -gdb "tcp:127.0.0.1:$GDB_PORT" \
        -serial "file:$D/$1.txt" -display none -no-reboot \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 >/dev/null 2>&1 &
    QPID=$!
}
stop() {
    kill "$QPID" 2>/dev/null; wait "$QPID" 2>/dev/null; QPID=""
    [ -n "${S2LID_KEEP:-}" ] && mkdir -p "$S2LID_KEEP" && cp "$D"/*.txt "$D"/*.dbg "$S2LID_KEEP"/ 2>/dev/null
    return 0
}
section() { log "$1" | awk -v a="==$2==" -v b="==$3==" 'index($0,a){f=1;next} index($0,b){f=0} f'; }

echo "== 1. $CYCLES lid cycles: close -> suspend-to-idle -> open -> back =="
make_disk lid "$CYCLES" || { echo "mkfs failed"; tail -3 "$D/lid.mkfs"; exit 1; }
start lid "s2poll s2idleon"
for n in $(seq 1 "$CYCLES"); do
    wait_for lid "s2idle: sleep cycle=$n d3=" 60 || break
    sleep 1
    open_lid
    wait_for lid "s2idle: wake cycle=$n " 30 || break
done
wait_for lid "==END==" 60
stop
chk "boot picks suspend-to-idle with the LPS0 device from _CID" 1 "$(count lid 'sleep: mode=s2idle s3=0 lowpower_s0=[01] lps0=1')"
chk "powerd took the lid action 'sleep' $CYCLES times" "$CYCLES" "$(count lid 'powerd: lid closed mains=0 action=sleep')"
chk "$CYCLES suspend-to-idle sleeps" "$CYCLES" "$(count lid 's2idle: sleep cycle=[0-9]* d3=')"
chk "every wake came from the lid opening" "$CYCLES" "$(count lid 's2idle: wake cycle=[0-9]* cause=lid')"
chk "the window server got 'resumed' back $CYCLES times" "$CYCLES" "$(count lid 'standby: reply=1')"
chk "powerd saw the lid open again after each sleep" "$CYCLES" "$(count lid 'powerd: lid opened mains=')"
chk "every device that took D3 (NIC, disk, audio) reports D0 after the wake" 0 "$(log lid | awk '/s2idle: sleep cycle=/{split($4,a,"=");d=a[2]} /s2idle: wake cycle=/{split($6,b,"=");if(b[2]!=d)n++} END{print n+0}')"
chk "LPS0 entry sequence (screen off, MS entry, Intel entry) every cycle" "$CYCLES" "$(grep -ao 'M3I3M7I5' "$D/lid.dbg" | wc -l | tr -d ' ')"
chk "LPS0 exit sequence (Intel exit, MS exit, screen on) every cycle" "$CYCLES" "$(grep -ao 'I6M8M4I4' "$D/lid.dbg" | wc -l | tr -d ' ')"
chk "the desktop script ran to its end after the last wake" 1 "$(count lid '==END==')"
chk "network back after the last wake: DHCP lease and ping replies" 1 "$(section lid NET SLEEP | grep -ac ' [1-9] received')"
chk "/proc/sleep: cycles=$CYCLES" 1 "$(section lid SLEEP END | grep -ac "^cycles $CYCLES\$")"
chk "/proc/sleep right after boot: lid open (1), not unknown (2)" 1 "$(section lid BOOTSLEEP BOOTEND | grep -ac '^lid 1$')"
chk "/proc/sleep: no failed _LID evaluation" 1 "$(section lid SLEEP END | grep -ac '^lid_errors 0$')"
chk "/proc/sleep: no AML error recorded for _LID" 1 "$(section lid SLEEP END | grep -ac '^lid_aml_error 0$')"
chk "/proc/sleep: lid open (1) at the end" 1 "$(section lid SLEEP END | grep -ac '^lid 1$')"

echo "== 2. default: standby only turns the screen and backlight off =="
make_disk off 1 || { echo "mkfs failed"; exit 1; }
start off ""
wait_for off "sleep: screen off only" 60
sleep 1
open_lid
wait_for off "powerd: lid opened mains=" 30
wait_for off "==END==" 60
stop
chk "no sleep word selects the screen-off mode" 1 "$(section off SLEEP END | grep -ac '^mode screen_off$')"
chk "the lid close turned the screen off" 1 "$(count off 'sleep: screen off only')"
chk "no suspend-to-idle sleep" 0 "$(count off 's2idle: sleep cycle=')"
chk "powerd saw the lid open after the screen-off standby" 1 "$(count off 'powerd: lid opened mains=')"
chk "/proc/sleep counts the screen-off standby" 1 "$(section off SLEEP END | grep -ac '^screen_off 1$')"

echo "== 3. real Surface Laptop 4 tables: _LID reads GNVS/GPIO SystemMemory regions above the mapped RAM =="
# The installed SL4 reported lid 2 (unknown), lid_errors growing, lid_aml_error 10 (ERR_REGION) because region_check
# refused every SystemMemory region above the identity-mapped RAM. The fake-lid ASL above never touches such a region.
python3 -I tools/acpi/prep_corpus.py tools/acpi/real/surface-laptop-4 "$D/sl4" >/dev/null 2>&1 || { echo "prep_corpus failed"; exit 1; }
# The SL4 tables put GNVS/SANV at 0x96B9xxxx: RAM must exist there for the loader devices.
MEM_ARGS=(-machine pc,max-ram-below-4g=3G -m 4096)
TABLES=()
for f in "$D"/sl4/*.aml; do TABLES+=(-acpitable "file=$f"); done
# ASLB (graphics opregion address, a field of SANV) is 0 without firmware; region_bind refuses base 0.
cp tools/acpi/real/surface-laptop-4/DSDT "$D/sl4dsdt.dat"
( cd "$D" && iasl -d sl4dsdt.dat >/dev/null 2>&1 )
mkdir -p "$D/nvs"
read -r -a FW_VALUES <<< "$(python3 -I tools/touchhp/nvs.py "$D/sl4dsdt.dsl" args "$D/nvs" SANV.ASLB=0xE0000000)"
printf 'echo ==BOOTSLEEP==\ncat /proc/sleep\necho ==BOOTEND==\nsleep -m 4000\necho ==SLEEP==\ncat /proc/sleep\necho ==END==\n' > "$D/sl4.sh"
bash tools/mkfsfi/mkfs.sh build "$D/sl4.img" 20000 /lib/ "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf" \
    /bin/ /etc/ /run/ /tmp/ /t/ /proc/ /dev/ /system/ /var/ "/etc/power.conf=$D/power.conf" \
    "/bin/sh=$D/bin/sh.elf" "/bin/echo=$D/bin/echo.elf" "/bin/sleep=$D/bin/sleep.elf" "/bin/cat=$D/bin/cat.elf" \
    "/t/s.sh=$D/sl4.sh" > "$D/sl4.mkfs" 2>&1
start sl4 ""
wait_for sl4 "==END==" 90
stop
chk "SL4: no region rejected by region_check" 0 "$(count sl4 'aml: region rejected')"
chk "SL4: /proc/sleep lid open (1) right after boot, not unknown (2)" 1 "$(section sl4 BOOTSLEEP BOOTEND | grep -ac '^lid 1$')"
chk "SL4: /proc/sleep lid_errors 0 at the end" 1 "$(section sl4 SLEEP END | grep -ac '^lid_errors 0$')"
chk "SL4: /proc/sleep lid_aml_error 0 at the end" 1 "$(section sl4 SLEEP END | grep -ac '^lid_aml_error 0$')"
chk "SL4: /proc/sleep lid open (1) at the end" 1 "$(section sl4 SLEEP END | grep -ac '^lid 1$')"

echo; echo "s2idle lid: $OK ok, $FAIL fail"
[ "$FAIL" -eq 0 ]
