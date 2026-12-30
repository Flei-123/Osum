#!/usr/bin/env bash
#
# Usage:  bash tools/k17/run.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/qemu.sh          # $QEMU_X86, $OSUM_QEMU_ACCEL
ROOT=$(pwd)
export FIRNLIB="$ROOT/lib"
. tools/lib/firnenv.sh
firnenv_need_firnc1
FC1=$FIRNC1
ULD=kernel/user/user.ld
. tools/kpfad.sh
K_SYS=$(kfi sys)       || exit 1
K_KSTATE=$(kfi kstate) || exit 1
K_XHCI=$(kfi xhci)     || exit 1
K_USB=$(kfi usb)       || exit 1
K_PS2M=$(kfi ps2m)     || exit 1
BLOCKS=4096
PROGS="sh cat echo ls cp rm mkdir wc grep head true false ps mount umount k17"

TMPD=$(mktemp -d)
K_KSTATE="$TMPD/kstate_all.fi"
cat kernel/lib/kstate/*.fi kernel/lib/modes/*.fi > "$K_KSTATE"
# The call numbers moved into the sys/ submodules.
K_SYS="$TMPD/sys_all.fi"
cat kernel/sys/sys.fi kernel/sys/sys/*.fi > "$K_SYS"
trap '[ -n "${K17_KEEP:-}" ] && cp -a "$TMPD" "$K17_KEEP"; rm -rf "$TMPD"' EXIT

pass=0
fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }

num() { # name wert op soll
    if [ -z "${2:-}" ]; then bad "$1: no number found (expected $3 $4)"; return; fi
    if [ "$2" -"$3" "$4" ] 2>/dev/null; then ok "$1: $2"
    else bad "$1: $2, erwartet $3 $4"; fi
}
gleich() { # name soll ist
    if [ "$2" = "$3" ]; then ok "$1 ($2)"
    else
        bad "$1"
        printf '        soll: %s\n' "$(printf '%s' "$2" | head -c 300)"
        printf '        ist : %s\n' "$(printf '%s' "$3" | head -c 300)"
    fi
}
hat() { grep -qaF "$2" "$1" && ok "$3" || bad "$3 -- '$2' fehlt"; }
hat_nicht() { grep -qaF "$2" "$1" && bad "$3 -- '$2' steht da und sollte nicht" || ok "$3"; }

gleiche_datei() { # name a b mindestzeilen
    local na nb
    na=$(wc -l < "$2" 2>/dev/null || echo 0)
    nb=$(wc -l < "$3" 2>/dev/null || echo 0)
    if [ "${na:-0}" -lt "$4" ] || [ "${nb:-0}" -lt "$4" ]; then
        bad "$1 -- one side is too short ($na and $nb lines, at least $4)"
        return
    fi
    if cmp -s "$2" "$3"; then
        ok "$1 ($na lines, octet for octet)"
    else
        bad "$1"
        diff "$2" "$3" | head -8 | sed 's/^/        /'
    fi
}

wert() { grep -a -m1 "^k17: $2 = " "$1" 2>/dev/null | sed 's/.* = //' | tr -d '\r\000'; }
sagt() { # datei name soll beschreibung
    local got
    got=$(wert "$1" "$2")
    if [ -z "$got" ]; then bad "$4 -- no line 'k17: $2 ='"; return; fi
    if [ "$got" = "$3" ]; then ok "$4 ($2 = $got)"
    else bad "$4 -- $2 = $got, erwartet $3"; fi
}
uz() { grep -a "^usb: keys=" "$1" 2>/dev/null | tail -1 | tr -d '\000' \
        | grep -oE "$2=[0-9]+" | tail -1 | cut -d= -f2; }
us() { grep -a "^usb: devices=" "$1" 2>/dev/null | tail -1 | tr -d '\000' \
        | grep -oE "$2=[0-9]+" | tail -1 | cut -d= -f2; }
number_in() { grep -aE "^const $2: u64 = [0-9]+" "$1" | head -1 \
        | sed -E 's/^const [A-Za-z0-9_]+: u64 = ([0-9]+).*/\1/'; }

if ! command -v qemu-system-x86_64 >/dev/null 2>&1; then
    echo "K17: skipped, qemu-system-x86_64 missing"
    exit 0
fi
if ! qemu-system-x86_64 -device help 2>&1 | grep -q 'qemu-xhci'; then
    echo "K17: skipped, this QEMU does not know qemu-xhci"
    exit 0
fi
for w in mkfs.vfat mcopy mdir mtype sfdisk; do
    command -v "$w" >/dev/null 2>&1 || {
        echo "K17: skipped, $w missing (dosfstools/mtools/util-linux)"
        exit 0
    }
done

echo "== 1. the numbers, the vectors and the map of kdata =="

for n in 1701 1702; do
    grep -qE "= $n( |$)" "$K_SYS" && ok "the call number $n is in the kernel sys modules" \
        || bad "the call number $n is missing from the kernel sys modules"
done
stat_nr=$(number_in "$K_SYS" "SYS_OSUM_USBSTAT")
pull_nr=$(number_in "$K_SYS" "SYS_OSUM_USBPULL")
for v in "$stat_nr" "$pull_nr"; do
    if [ "${v:-0}" -ge 1701 ] && [ "${v:-0}" -le 1749 ]; then
        ok "the number $v is in the assigned pool 1701..1749"
    else
        bad "the number ${v:-missing} is OUTSIDE 1701..1749"
    fi
done
doppelt=$(grep -rn "u64 = 170[12]$" kernel/ lib/ 2>/dev/null \
    | grep -cv 'USBSTAT\|USBPULL\|USB_MINNR\|USB_MAXNR' || true)
num "andere Verwendungen der Nummern 1701/1702 im Baum" "${doppelt:-0}" eq 0

grep -q 'const VEC_XHCI: u64 = 43' kernel/arch/x86_64/trap.fi \
    && ok "the notification vector of the controller is 43 (kernel/arch/x86_64/trap.fi)" \
    || bad "VEC_XHCI is not 43 in kernel/arch/x86_64/trap.fi"
grep -q 'const VEC_XHCI: u64 = 43' "$K_XHCI" \
    && ok "and the same number is in the driver" \
    || bad "VEC_XHCI in $K_XHCI does not match"

if python3 tools/kernel/memmap.py kernel > "$TMPD/karte.txt" 2>&1; then
    ok "the memory map of kdata: $(tail -1 "$TMPD/karte.txt")"
else
    bad "tools/kernel/memmap.py meldet Kollisionen"
    sed 's/^/        /' "$TMPD/karte.txt" | head -10
fi
hat "$TMPD/karte.txt" "0 collisions" "keine zwei Bereiche ueberschneiden sich"
k17off=$(grep -aE '^const K17_OFF: u64 = 0x[0-9A-Fa-f]+' "$K_KSTATE" | grep -oE '0x[0-9A-Fa-f]+')
k17max=$(grep -aE '^const K17_MAX: u64 = 0x[0-9A-Fa-f]+' "$K_KSTATE" | grep -oE '0x[0-9A-Fa-f]+')
gleich "der Vorrat dieser Runde faengt bei 0x50000 an" "0x50000" "$k17off"
gleich "und ist acht Seiten gross" "0x8000" "$k17max"
a=$(grep -aE '^const KDATA_SIZE: u64 = 0x[0-9A-Fa-f]+' "$K_KSTATE" | grep -oE '0x[0-9A-Fa-f]+')
b=$(grep -aE '\.set KDATA_SIZE, 0x[0-9A-Fa-f]+' kernel/arch/x86_64/boot.s | grep -oE '0x[0-9A-Fa-f]+' | head -1)
gleich "KDATA_SIZE steht in kstate.fi und boot.s gleich" "$a" "$b"
kopie_kernel() { # ziel
    mkdir -p "$1"
    ( cd kernel && find . -name '*.fi' -exec cp --parents {} "$1/" \; )
}
GG="$TMPD/kernel-gg"; kopie_kernel "$GG"
ende17=$(( $(printf '%d' "$k17off") + $(printf '%d' "$k17max") ))
if [ "$ende17" -le "$(printf '%d' "$a")" ]; then
    ok "the pool of this round ends at $(printf '0x%X' "$ende17"), KDATA_SIZE ist $a"
else
    bad "the pool ends at $(printf '0x%X' "$ende17"), KDATA_SIZE ist nur $a"
fi

# ---------------------------------------------------- der Modusvektor
#
for n in M_USB M_NOUSB M_USBPOLL M_NOHID M_NOMSC M_UNPLUG M_NOUSBIRQ \
         M_USBSTICK M_USBHOLD; do
    v=$(number_in "$K_KSTATE" "$n")
    if [ -n "${v:-}" ] && [ "$v" -ge 384 ] && [ "$v" -le 447 ]; then
        ok "$n is in word 6 of the mode vector (index $v)"
    else
        bad "$n has the index ${v:-missing}, expected 384..447 (word 6)"
    fi
done
masken=$(grep -rac 'kstate\.MODE) &\|& modeadhoc\.M_' \
        --include='*.fi' kernel/ 2>/dev/null \
        | awk -F: '{s+=$2} END {print s+0}')
num "Stellen im Kernel, die den Modus noch als MASKE lesen" "${masken:-1}" eq 0

kopie_kernel "$GG"
sed -i 's/^const M_USB: u64 = 384/const M_USB: u64 = 321/' "$GG/lib/"modes/modeadhoc.fi
if python3 tools/kernel/memmap.py "$GG" > "$TMPD/karte-gg3.txt" 2>&1; then
    bad "CONTROL: M_USB placed on the index of M_PWR and the checker is silent"
else
    ok "CONTROL: two mode names on one index -- the checker raises the alarm"
fi
kopie_kernel "$GG"
sed -i 's/^const M_USB: u64 = 384/const M_USB: u64 = 140737488355328/' "$GG/lib/"modes/modeadhoc.fi
if python3 tools/kernel/memmap.py "$GG" > "$TMPD/karte-gg4.txt" 2>&1; then
    bad "CONTROL: an old mask as mode index and the checker is silent"
else
    ok "CONTROL: a forgotten mask (1<<47) behind the vector -- the checker raises the alarm"
fi

kopie_kernel "$GG"
sed -i 's/^const EVT_OFF: u64 = 0x52000/const EVT_OFF: u64 = 0x56000/' "$GG/drv/usb/xhci.fi"
if python3 tools/kernel/memmap.py "$GG" > "$TMPD/karte-gg.txt" 2>&1; then
    bad "CONTROL: EVT_OFF placed at 0x56000 (the device sets) and the checker is silent"
else
    ok "CONTROL: a ring outside the pool -- the map checker raises the alarm"
fi
kopie_kernel "$GG"
sed -i 's/^const DESC_OFF: u64 = 0x56000/const DESC_OFF: u64 = 0x53800/' "$GG/usb/usb/usbbase.fi"
if python3 tools/kernel/memmap.py "$GG" > "$TMPD/karte-gg2.txt" 2>&1; then
    bad "CONTROL: DESC_OFF placed inside the input context, checker is silent"
else
    ok "CONTROL: two pieces of the USB area on top of each other -- the checker raises the alarm"
fi

for f in fs.fi fat.fi vfs.fi ofs.fi part.fi; do
    n=$(grep -acE '(^|[^a-z_])usb\.' "kernel/$f" 2>/dev/null || true)
    if [ "${n:-0}" -eq 0 ]; then ok "kernel/$f calls no usb.* -- the block layer carries it"
    else bad "kernel/$f ruft usb.* ($n mal)"; fi
done

# ================================================================ 2. bauen

echo "== 2. build: the kernel and the programs, from both compilers =="
as --64 -o "$TMPD/crt.o" kernel/user/crt.s 2>/dev/null \
    || bad "crt.s cannot be assembled"
baue() { # stufe
    local s=$1 cc p rc=0
    if [ "$s" = 0 ]; then cc="$FIRNC"; else cc="$FC1"; fi
    bash tools/build-kernel.sh "$TMPD/k$s.mb" --stufe "$s" > "$TMPD/k$s.log" 2>&1 || {
        bad "firnc$s: the kernel cannot be built"
        sed 's/^/        /' "$TMPD/k$s.log" | head -12
        return 1
    }
    for p in $PROGS; do
        "$cc" "kernel/user/$p.fi" -o "$TMPD/$p$s.o" > "$TMPD/e$p$s" 2>&1 || {
            bad "firnc$s does not compile $p.fi"
            sed 's/^/        /' "$TMPD/e$p$s" | head -8
            rc=1
            continue
        }
        ld -T "$ULD" --defsym=USER_ENTRY="_F$s.u_start" \
            -o "$TMPD/$p$s.elf" "$TMPD/crt.o" "$TMPD/$p$s.o" 2>"$TMPD/ld.err" || {
            bad "firnc$s: ld scheitert an $p"; rc=1; continue; }
        strip --strip-all "$TMPD/$p$s.elf"
    done
    return $rc
}
baue 0 || { echo "K17: $pass passed, $((fail+1)) failed"; exit 1; }
ok "firnc0: der Kern ($(stat -c%s "$TMPD/k0.mb") Oktette) und $(echo $PROGS | wc -w) Programme"
if baue 1; then
    ok "firnc1: the same from the compiler written in Firn"
else
    bad "firnc1 does not build this round"
fi
zeilen=$(cat "$K_XHCI" "$K_USB" | wc -l)
num "Zeilen Treiber, die diese Runde geschrieben hat" "$zeilen" gt 1200

# Die Wurzelplatte.
MKARGS=""
for p in $PROGS; do MKARGS="$MKARGS /bin/$p=$TMPD/${p}0.elf"; done
bash tools/mkfsfi/mkfs.sh build "$TMPD/root.img" "$BLOCKS" \
    /bin/ /proc/ /dev/ /mnt/ /usb/ $MKARGS > "$TMPD/mkfs.log" 2>&1 \
    && ok "the root disk is there: $(tail -1 "$TMPD/mkfs.log")" \
    || { bad "mkfs.py scheitert"; sed 's/^/        /' "$TMPD/mkfs.log" | head -5; }

printf 'from linux to stick\n' > "$TMPD/host.txt"
dd if=/dev/zero of="$TMPD/fat.img" bs=1M count=48 status=none
mkfs.vfat -F 32 -s 1 -n USBSTICK "$TMPD/fat.img" >/dev/null 2>&1 \
    && ok "mkfs.vfat created a FAT32 for the stick" \
    || bad "mkfs.vfat scheitert"
mcopy -i "$TMPD/fat.img" "$TMPD/host.txt" ::host.txt \
    && ok "mcopy hat host.txt hineingelegt (20 octets)" \
    || bad "mcopy scheitert"
dd if=/dev/zero of="$TMPD/stick.img" bs=1M count=64 status=none
printf 'label: dos\nstart=2048, type=c\n' | sfdisk "$TMPD/stick.img" >/dev/null 2>&1 \
    && ok "sfdisk wrote an MBR table (type 0x0C, FAT32 LBA)" \
    || bad "sfdisk scheitert"
dd if="$TMPD/fat.img" of="$TMPD/stick.img" bs=512 seek=2048 conv=notrunc status=none

# ============================================================== die Laeufe

XHCI=(-device qemu-xhci,id=xhci)
KBD=(-device usb-kbd)
MOUSE=(-device usb-mouse)

lauf() { # name kernel kommandozeile [qemu-argumente...]
    local name=$1 img=$2 app=$3
    shift 3
    cp "$TMPD/root.img" "$TMPD/live-$name.img"
    cp "$TMPD/stick.img" "$TMPD/live2-$name.img"
    timeout 240 $QEMU_X86 -kernel "$img" -m 256 -append "$app keylog" \
        -serial "file:$TMPD/$name.txt" -display none -no-reboot -vga std \
        -drive "file=$TMPD/live-$name.img,format=raw,if=ide,index=0" \
        "$@" -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
    echo $?
}
lauf_stick() { # name kernel kommandozeile [weitere qemu-argumente...]
    local name=$1 img=$2 app=$3
    shift 3
    cp "$TMPD/root.img" "$TMPD/live-$name.img"
    cp "$TMPD/stick.img" "$TMPD/live2-$name.img"
    timeout 240 $QEMU_X86 -kernel "$img" -m 256 -append "$app keylog" \
        -serial "file:$TMPD/$name.txt" -display none -no-reboot -vga std \
        -drive "file=$TMPD/live-$name.img,format=raw,if=ide,index=0" \
        "$@" -drive "id=stk,file=$TMPD/live2-$name.img,format=raw,if=none" \
        -device usb-storage,drive=stk \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
    echo $?
}

mauslauf() { # name kernel kommandozeile marke monitordatei [qemu-args...]
    local name=$1 img=$2 app=$3 marke=$4 mon=$5
    shift 5
    local sock="$TMPD/mon-$name.sock"
    rm -f "$sock" "$TMPD/$name.txt" "$TMPD/$name.rc"
    cp "$TMPD/root.img" "$TMPD/live-$name.img"
    ( timeout 240 $QEMU_X86 -kernel "$img" -m 256 -append "$app keylog" \
        -serial "file:$TMPD/$name.txt" -display none -no-reboot -vga std \
        -drive "file=$TMPD/live-$name.img,format=raw,if=ide,index=0" \
        -monitor "unix:$sock,server,nowait" \
        "$@" -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
      echo $? > "$TMPD/$name.rc" ) &
    local pid=$!
    local i=0
    while [ $i -lt 600 ]; do
        grep -qa "$marke" "$TMPD/$name.txt" 2>/dev/null && break
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.1; i=$((i+1))
    done
    python3 tools/wm/monitor.py "$sock" "$mon" > "$TMPD/$name.monlog" 2>&1
    wait $pid 2>/dev/null
    rm -f "$sock"
    RC=$(cat "$TMPD/$name.rc" 2>/dev/null || echo 99)
}

tastenlauf() { # name kernel kommandozeile marke -- tasten... -- qemu-args...
    local name=$1 img=$2 app=$3 marke=$4
    shift 4
    [ "${1:-}" = "--" ] && shift
    local tasten=()
    while [ $# -gt 0 ] && [ "$1" != "--" ]; do tasten+=("$1"); shift; done
    [ "${1:-}" = "--" ] && shift
    local sock="$TMPD/mon-$name.sock"
    rm -f "$sock" "$TMPD/$name.txt" "$TMPD/$name.rc"
    cp "$TMPD/root.img" "$TMPD/live-$name.img"
    ( timeout 240 $QEMU_X86 -kernel "$img" -m 256 -append "$app keylog" \
        -serial "file:$TMPD/$name.txt" -display none -no-reboot -vga std \
        -drive "file=$TMPD/live-$name.img,format=raw,if=ide,index=0" \
        -monitor "unix:$sock,server,nowait" \
        "$@" -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1
      echo $? > "$TMPD/$name.rc" ) &
    local pid=$!
    python3 tools/k11/keys.py "$sock" "$TMPD/$name.txt" "$marke" \
        "${tasten[@]}" > "$TMPD/$name.tasten" 2>&1
    wait $pid 2>/dev/null
    rm -f "$sock"
    RC=$(cat "$TMPD/$name.rc" 2>/dev/null || echo 99)
}

echo "== 3. the controller: found via PCI, set up, notifications =="
rc=$(lauf_stick hc "$TMPD/k0.mb" "usb nokbd nosched noproc nofs" \
    "${XHCI[@]}" "${KBD[@]}" "${MOUSE[@]}")
num "der Kern beendet sich selbst (21)" "$rc" eq 21
H="$TMPD/hc.txt"
hat "$H" "class=0c:03:30 usb" "PCI findet den Regler an seiner KLASSE (0c:03:30 = xHCI)"
hat "$H" "usb: xhci slots=" "der Regler ist aufgesetzt und meldet sich"
ports=$(grep -a 'usb: xhci' "$H" | grep -oE 'ports=[0-9]+' | cut -d= -f2)
slots=$(grep -a 'usb: xhci' "$H" | grep -oE 'slots=[0-9]+' | cut -d= -f2)
ctx=$(grep -a 'usb: xhci' "$H" | grep -oE 'ctx=[0-9]+' | cut -d= -f2)
num "Anschluesse, die der Regler SELBST meldet (HCSPARAMS1)" "$ports" ge 4
num "Steckplaetze, die er anbietet" "$slots" ge 4
gleich "die Groesse eines Zusammenhangs, aus HCCPARAMS1 gelesen" "32" "$ctx"
irqs=$(uz "$H" irqs)
evts=$(uz "$H" events)
num "Meldungen des Reglers, wirklich auf Vektor 43 angekommen" "${irqs:-0}" ge 10
num "Ereignisse, die aus dem Ereignisring geholt wurden" "${evts:-0}" ge 10
gleich "jede Meldung hat mindestens ein Ereignis gebracht" "1" \
    "$([ "${evts:-0}" -ge "${irqs:-0}" ] && echo 1 || echo 0)"
num "Fehler des Reglers im ganzen Lauf" "$(uz "$H" xhcierr)" eq 0
num "Zusagen, die die Schicht ueber sich selbst macht" "$(uz "$H" selftest)" eq 8

rc=$(lauf kein "$TMPD/k0.mb" "usb nokbd nosched noproc nofs")
num "ohne -device qemu-xhci beendet sich der Kern trotzdem sauber" "$rc" eq 21
hat "$TMPD/kein.txt" "usb: no controller" "und sagt, dass keiner da ist"
hat_nicht "$TMPD/kein.txt" "usb: xhci slots=" "und setzt nichts auf"
rc=$(lauf_stick nousb "$TMPD/k0.mb" "usb nousb nokbd nosched noproc nofs" \
    "${XHCI[@]}" "${KBD[@]}" "${MOUSE[@]}")
num "mit nousb beendet sich der Kern sauber" "$rc" eq 21
hat "$TMPD/nousb.txt" "usb: nousb" "die Gegenprobe sagt es"
hat_nicht "$TMPD/nousb.txt" "usb: port=" "und KEIN Geraet wird aufgezaehlt"
hat_nicht "$TMPD/nousb.txt" "usb: keys=" "und es gibt keine Zahlen dieser Runde"
rc=$(lauf_stick ohne "$TMPD/k0.mb" "nokbd nosched noproc nofs" \
    "${XHCI[@]}" "${KBD[@]}" "${MOUSE[@]}")
num "ohne das Wort usb beendet sich der Kern sauber" "$rc" eq 21
hat "$TMPD/ohne.txt" "usb: skipped" "und meldet genau eine Zeile"
hat_nicht "$TMPD/ohne.txt" "usb: xhci" "und setzt den Regler NICHT auf"

# ============================================ 4. die Aufzaehlung

echo "== 4. the enumeration: three devices, recognised by their class =="
hat "$H" "class=03:01:01 driver=kbd" "die Tastatur, an Klasse 03:01:01 (HID/Boot/Tastatur)"
hat "$H" "class=03:01:02 driver=mouse" "die Maus, an Klasse 03:01:02 (HID/Boot/Maus)"
hat "$H" "class=08:06:50 driver=msc" "der Stick, an Klasse 08:06:50 (Massenspeicher/SCSI/BOT)"
num "aufgezaehlte Geraete" "$(uz "$H" devices)" eq 3
num "Aufzaehlungen, die durchgelaufen sind" "$(us "$H" enums)" eq 3
sl=$(grep -a 'usb: port=' "$H" | grep -oE 'slot=[0-9]+' | cut -d= -f2 | sort -u | wc -l)
num "verschiedene Steckplaetze fuer drei Geraete" "$sl" eq 3
pt=$(grep -a 'usb: port=' "$H" | grep -oE 'port=[0-9]+' | cut -d= -f2 | sort -u | wc -l)
num "verschiedene Anschluesse" "$pt" eq 3
num "Kommandos an den Regler (Steckplatz, Adresse, Endpunkte)" \
    "$(us "$H" cmds)" ge 9

rc=$(lauf_stick nohid "$TMPD/k0.mb" "usb nohid nokbd nosched noproc nofs" \
    "${XHCI[@]}" "${KBD[@]}" "${MOUSE[@]}")
num "mit nohid beendet sich der Kern sauber" "$rc" eq 21
hat_nicht "$TMPD/nohid.txt" "driver=kbd" "GEGENPROBE nohid: keine Tastatur"
hat_nicht "$TMPD/nohid.txt" "driver=mouse" "GEGENPROBE nohid: keine Maus"
hat "$TMPD/nohid.txt" "driver=msc" "aber der Stick wird weiter angenommen"
# GEGENPROBE: `nomsc`.
rc=$(lauf_stick nomsc "$TMPD/k0.mb" "usb nomsc nokbd nosched noproc nofs" \
    "${XHCI[@]}" "${KBD[@]}" "${MOUSE[@]}")
num "mit nomsc beendet sich der Kern sauber" "$rc" eq 21
hat_nicht "$TMPD/nomsc.txt" "driver=msc" "GEGENPROBE nomsc: kein Blockgeraet"
hat "$TMPD/nomsc.txt" "driver=kbd" "aber die Tastatur wird weiter angenommen"

# ================================= 5. DIE TASTATUR, ZWEIMAL DERSELBE TEST

echo "== 5. the keyboard: the same test over USB and over PS/2 =="
TASTEN=(text:"echo hallo" ret warte:0.8 text:"echo zwei drei" ret warte:0.8 text:exit ret warte:0.8)

tastenlauf kbdusb "$TMPD/k0.mb" "osum usb nosched noproc" "osum: bin " \
    -- "${TASTEN[@]}" -- "${XHCI[@]}" "${KBD[@]}"
num "der USB-Lauf beendet sich selbst (21)" "$RC" eq 21
tastenlauf kbdps2 "$TMPD/k0.mb" "osum nosched noproc" "osum: bin " \
    -- "${TASTEN[@]}" --
num "der PS/2-Lauf beendet sich selbst (21)" "$RC" eq 21

kus=$(uz "$TMPD/kbdusb.txt" keys)
num "Tasten, die durch den USB-Weg gegangen sind" "${kus:-0}" ge 24
hat_nicht "$TMPD/kbdps2.txt" "usb: keys=" "im PS/2-Lauf gibt es diesen Weg gar nicht"

grep -aoE 'key: .*' "$TMPD/kbdusb.txt" | sed 's/^[^k]*//' | tr -d '\000' > "$TMPD/kbdusb.keys"
grep -aoE 'key: .*' "$TMPD/kbdps2.txt" | sed 's/^[^k]*//' | tr -d '\000' > "$TMPD/kbdps2.keys"
gleiche_datei "DIESELBEN ZEICHEN: die key-Zeilen beider Laeufe" \
    "$TMPD/kbdusb.keys" "$TMPD/kbdps2.keys" 24
gleich "so viele key-Zeilen, wie der USB-Treiber Tasten gezaehlt hat" \
    "$(wc -l < "$TMPD/kbdusb.keys")" "${kus:-0}"

schale() { sed -n '/sh: ready/,/sh: bye/p' "$1" | tr -d '\000' \
    | grep -avE '^(elf:|usb:|k17:)'; }
schale "$TMPD/kbdusb.txt" > "$TMPD/kbdusb.sh"
schale "$TMPD/kbdps2.txt" > "$TMPD/kbdps2.sh"
gleiche_datei "DIESELBE SHELL-SITZUNG, Oktett fuer Oktett" \
    "$TMPD/kbdusb.sh" "$TMPD/kbdps2.sh" 8
grep -qa '^hallo$' "$TMPD/kbdusb.sh" \
    && ok "and it really contains what was typed ('hallo')" \
    || { bad "'hallo' steht nicht im Mitschnitt des USB-Laufs"
         head -12 "$TMPD/kbdusb.sh" | sed 's/^/        /'; }
grep -qa '^zwei drei$' "$TMPD/kbdusb.sh" \
    && ok "and the second line, with a space in it" \
    || bad "'zwei drei' fehlt"

# 26.09.2026 (Dell 9020): THE NUMERIC KEYPAD AND THE ISO KEY, over USB and
# PS/2. the Boss: "no pipe, and the keypad does nothing with Num Lock on".
# The ISO key (USB usage 0x64, `less` in QEMU) was past the end of the USB
# table; keypad digits fell through every table. Num Lock starts ON.
# After `num_lock` (now OFF) KP 1 must NOT type a 1 (it is End).
NUMPAD=(nowait:ctrl-alt-l kp_1 kp_2 kp_3 kp_add kp_subtract kp_multiply kp_divide kp_decimal less shift-less alt_r-less nowait:num_lock nowait:kp_1 ret warte:0.5 text:exit ret warte:0.8)
tastenlauf kpusb "$TMPD/k0.mb" "osum usb nosched noproc" "osum: bin " \
    -- "${NUMPAD[@]}" -- "${XHCI[@]}" "${KBD[@]}"
tastenlauf kpps2 "$TMPD/k0.mb" "osum nosched noproc" "osum: bin " \
    -- "${NUMPAD[@]}" --
for kp in kpusb kpps2; do
    got=$(grep -aoE '(^|[^a-z])key: .' "$TMPD/$kp.txt" | sed 's/^[^k]*key: //' | tr -d '\n\000')
    case "$got" in
        "123+-*/,<>|"*) ok "$kp: keypad and ISO key type 123+-*/,<>| ($got)" ;;
        *) bad "$kp: keypad/ISO key typed '$got', expected 123+-*/,<>| first"
           sed 's/^/        /' "$TMPD/$kp.tasten" | head -8
           grep -a -E 'key|kbd|layout|sh:' "$TMPD/$kp.txt" | tail -15 | sed 's/^/        /' ;;
    esac
    ones=$(printf '%s' "$got" | tr -cd '1' | wc -c)
    gleich "$kp: with Num Lock off KP 1 types no digit (exactly one '1')" "1" "$ones"
done

tastenlauf kbdnoirq "$TMPD/k0.mb" "osum usb usbnoirq nosched noproc" "osum: bin " \
    -- text:"echo hallo" ret warte:1.5 text:exit ret warte:1.0 \
    -- "${XHCI[@]}" "${KBD[@]}"
num "GEGENPROBE usbnoirq: der Kern beendet sich trotzdem" "$RC" eq 21
irq_full=$(uz "$TMPD/kbdusb.txt" irqs)
irq_masked=$(uz "$TMPD/kbdnoirq.txt" irqs)
ev_masked=$(uz "$TMPD/kbdnoirq.txt" events)
[ "${irq_full:-0}" -gt 0 ] && [ "${irq_masked:-1}" -eq 0 ] \
    && ok "CONTROL usbnoirq: the masked vector delivers no interrupt -- $irq_masked instead of $irq_full" \
    || bad "CONTROL usbnoirq: $irq_masked interrupts with the vector masked, $irq_full in the full run"
[ "${ev_masked:-0}" -gt 0 ] \
    && ok "CONTROL usbnoirq: the watchdog still drains the event ring ($ev_masked events)" \
    || bad "CONTROL usbnoirq: no events drained without interrupts"
grep -qa '^hallo$' "$TMPD/kbdnoirq.txt" \
    && ok "CONTROL usbnoirq: the watchdog carries the typed line to the shell" \
    || bad "CONTROL usbnoirq: the typed line never reached the shell"

: > "$TMPD/leer.mon"
mauslauf kbdpoll "$TMPD/k0.mb" \
    "usb usbnoirq usbpoll usbhold nokbd nosched noproc nofs" \
    "k17: hold" "$TMPD/leer.mon" "${XHCI[@]}" "${KBD[@]}"
num "GEGENPROBE usbpoll: der Kern beendet sich sauber" "$RC" eq 21
num "GEGENPROBE usbpoll: Meldungen auf Vektor 43" "$(uz "$TMPD/kbdpoll.txt" irqs)" eq 0
num "GEGENPROBE usbpoll: Ereignisse trotzdem geholt" \
    "$(uz "$TMPD/kbdpoll.txt" events)" ge 10

# ==================================================== 6. die Maus

echo "== 6. the mouse: ten movements and a click, on the dot =="
M="$TMPD/maus.mon"
{
    for i in 1 2 3 4 5 6 7 8; do echo "mouse_move -100 -100"; echo "warte 0.25"; done
    echo "mouse_move 100 60"; echo "warte 0.35"
    echo "mouse_move 100 60"; echo "warte 0.35"
    echo "mouse_button 1"; echo "warte 0.5"
    echo "mouse_button 0"; echo "warte 1.0"
} > "$M"
mauslauf maus "$TMPD/k0.mb" "usb usbhold nokbd nomouse nosched noproc nofs" \
    "k17: hold" "$M" "${XHCI[@]}" "${MOUSE[@]}"
num "der Mauslauf beendet sich selbst (21)" "$RC" eq 21
hat "$TMPD/maus.txt" "k17: hold" "der Kern haelt still, bevor der Zeiger bewegt wird"
gleich "der Zeiger steht danach auf x=200 (acht Anschlaege, dann 2 x 100)" \
    "200" "$(uz "$TMPD/maus.txt" mx)"
gleich "und auf y=120 (2 x 60)" "120" "$(uz "$TMPD/maus.txt" my)"
gleich "genau EIN Klick, gezaehlt an der Flanke im PS/2-Paketpfad" \
    "1" "$(uz "$TMPD/maus.txt" mclk)"
num "Berichte, die die Maus geschickt hat" "$(uz "$TMPD/maus.txt" reports)" ge 10
gleich "so viele PS/2-Pakete wie Berichte -- jeder Bericht wird EIN Paket" \
    "$(uz "$TMPD/maus.txt" reports)" "$(uz "$TMPD/maus.txt" mpkt)"
gleich "die Taste ist am Ende wieder losgelassen" "0" "$(uz "$TMPD/maus.txt" mbtn)"

mauslauf mausohne "$TMPD/k0.mb" "usb usbhold nokbd nomouse nosched noproc nofs" \
    "k17: hold" "$M" "${XHCI[@]}" "${KBD[@]}"
num "GEGENPROBE: der Lauf ohne USB-Maus beendet sich sauber" "$RC" eq 21
num "GEGENPROBE: Berichte ohne Maus am Bus" "$(uz "$TMPD/mausohne.txt" moves)" eq 0
num "GEGENPROBE: PS/2-Pakete ohne Maus am Bus" "$(uz "$TMPD/mausohne.txt" mpkt)" eq 0

# ============================================ 7. der Stick

echo "== 7. the stick: mounted, read, written -- checked from outside =="
rc=$(lauf_stick stick "$TMPD/k0.mb" \
    "osum usb usbstick vfs nokbd nosched noproc nowlock script=k17" "${XHCI[@]}")
num "der Sticklauf beendet sich selbst (21)" "$rc" eq 21
S="$TMPD/stick.txt"
hat "$S" "usb: msc blocks=" "der Treiber hat READ CAPACITY gestellt"
hat "$S" "QEMU" "und INQUIRY liefert den Herstellernamen aus dem Geraet"
hat "$S" "k17: stick parts=1" "die MBR-Tafel des Sticks wurde gelesen"
hat "$S" "mount=1" "und das FAT32 darauf ist eingehaengt"
sagt "$S" ready 1 "Ring 3 sieht den Baum"
sagt "$S" msc 1 "Ring 3 sieht den Stick"
sagt "$S" bsize 512 "und seine Blockgroesse"
sagt "$S" blocks 131072 "und seine Groesse in Bloecken (64 MiB)"
sagt "$S" hostlen 20 "the host file is 20 octets long"
sagt "$S" hostok 1 "and its content matches octet for octet"
sagt "$S" wrote 14 "Osum schreibt 14 Oktette auf den Stick"
sagt "$S" reread 14 "und liest sie unmittelbar danach wieder"
sagt "$S" devdiff 1 "Stick und Wurzel haben zwei verschiedene st_dev"
sagt "$S" mscerr 0 "kein einziger Fehler im Bulk-Only-Transport"
num "SCSI-Befehle ueber den Stick" "$(wert "$S" mscio)" ge 20

mtype -i "$TMPD/live2-stick.img@@1048576" ::neu.txt > "$TMPD/vonaussen.txt" 2>/dev/null
printf 'osum-war-hier\n' > "$TMPD/soll.txt"
if [ -s "$TMPD/vonaussen.txt" ]; then
    gleiche_datei "WAS OSUM SCHRIEB, LIEST MTOOLS AUF DEM WIRT WIEDER" \
        "$TMPD/soll.txt" "$TMPD/vonaussen.txt" 1
else
    bad "mtools does not find ::neu.txt in the image of the stick"
fi
mdir -i "$TMPD/live2-stick.img@@1048576" :: > "$TMPD/mdir.txt" 2>&1
hat "$TMPD/mdir.txt" "host" "und host.txt liegt unveraendert daneben"
if command -v fsck.fat >/dev/null 2>&1; then
    dd if="$TMPD/live2-stick.img" of="$TMPD/nach.part" bs=512 skip=2048 \
        status=none
    if fsck.fat -n "$TMPD/nach.part" > "$TMPD/fsck.txt" 2>&1; then
        ok "fsck.fat: the file system is still one after Osum's write access"
    else
        bad "fsck.fat meckert"; head -6 "$TMPD/fsck.txt" | sed 's/^/        /'
    fi
else
    ok "(fsck.fat missing -- skipped)"
fi

rc=$(lauf_stick shellmount "$TMPD/k0.mb" \
    "osum usb vfs nokbd nosched noproc script=mount /dev/usb1 /usb vfat;ls /usb;cat /usb/host.txt;umount /usb" \
    "${XHCI[@]}")
num "der Lauf mit mount aus der Shell beendet sich selbst" "$rc" eq 21
hat "$TMPD/shellmount.txt" "host.txt" "/bin/mount haengt /dev/usb0 ein und ls sieht die Datei"
hat "$TMPD/shellmount.txt" "from linux to stick" "und cat liest sie"

rc=$(lauf ohnestick "$TMPD/k0.mb" \
    "osum usb vfs nokbd nosched noproc script=ls /dev" \
    "${XHCI[@]}" "${KBD[@]}")
num "GEGENPROBE ohne Stick: der Kern beendet sich sauber" "$rc" eq 21
hat_nicht "$TMPD/ohnestick.txt" "usb: msc blocks=" "GEGENPROBE: kein Massenspeicher"
devzeile() { sed -n '/sh: ready/,$p' "$1" | tr -d '\000' \
    | grep -a '^\./ \.\./ null' | tail -1; }
devA=$(devzeile "$TMPD/ohnestick.txt")
if [ -z "$devA" ]; then
    bad "COUNTER-PROOF: `ls /dev` printed nothing at all"
elif printf '%s' "$devA" | grep -qE '(^| )usb( |$)'; then
    bad "CONTROL: /dev/usb is in the directory although no stick is there"
else
    ok "CONTROL: /dev/usb is NOT in the directory ($devA)"
fi
rc=$(lauf_stick mitstick "$TMPD/k0.mb" \
    "osum usb vfs nokbd nosched noproc script=ls /dev" "${XHCI[@]}")
num "der Lauf MIT Stick beendet sich sauber" "$rc" eq 21
devB=$(devzeile "$TMPD/mitstick.txt")
if printf '%s' "$devB" | grep -qE '(^| )usb( |$)'; then
    ok "with a stick /dev/usb is in the directory ($devB)"
else
    bad "with a stick /dev/usb is missing from the directory: $devB"
fi

# ================================== 8. abziehen im Betrieb

echo "== 8. unplug during operation: ENODEV, and the kernel keeps running =="
sagt "$S" openfd 1 "vor dem Abziehen ist ein Deskriptor auf dem Stick offen"
sagt "$S" pull 1 "das Geraet wird abgezogen, WAEHREND er offen ist"
sagt "$S" afterread 19 "lesen auf dem OFFENEN Deskriptor: -ENODEV (19)"
sagt "$S" afterwrite 19 "schreiben darauf: -ENODEV"
sagt "$S" afteropen 19 "und ein neues Oeffnen desselben Pfades: -ENODEV"
sagt "$S" mscgone 0 "der Stick meldet sich nicht mehr als da"
sagt "$S" unplugs 1 "der Kern hat genau EIN Abziehen verbucht"
sagt "$S" rootwrite 14 "danach schreibt derselbe Prozess auf der WURZEL weiter"
sagt "$S" rootread 14 "und liest, was er geschrieben hat"
sagt "$S" done 1 "und kommt bis zum Ende"
hat_nicht "$S" "*** EXCEPTION" "kein einziger Ausnahmefehler in diesem Lauf"
hat_nicht "$S" "user fault" "und kein Prozess ist gestorben"
hat "$S" "kernel: done" "der Kern kommt an sein eigenes Ende"
hat "$S" "usb: unplug port=" "und sagt auf der Leitung, welcher Anschluss es war"

rc=$(lauf_stick nopull "$TMPD/k0.mb" \
    "osum usb usbstick vfs nokbd nosched noproc script=wc /usb/host.txt;cat /usb/host.txt" \
    "${XHCI[@]}")
num "GEGENPROBE ohne Abziehen: der Kern beendet sich sauber" "$rc" eq 21
hat "$TMPD/nopull.txt" "from linux to stick" "GEGENPROBE: ohne Abziehen liest derselbe Pfad die Datei"
hat_nicht "$TMPD/nopull.txt" "usb: unplug port=" "GEGENPROBE: und nichts wird abgezogen"

num "Anstecken im Betrieb im Regellauf (darf nicht anschlagen)" \
    "$(uz "$H" hotplugs)" eq 0
grep -qa 'usb.port_watch' kernel/arch/x86_64/trap.fi \
    && ok "the timer really looks (kernel/arch/x86_64/trap.fi)" \
    || bad "the timer has no look at the ports"

echo "== 9. the same from the compiler written in Firn =="
if [ -f "$TMPD/k1.mb" ]; then
    rc=$(lauf_stick stick1 "$TMPD/k1.mb" \
        "osum usb usbstick vfs nokbd nosched noproc nowlock script=k17" "${XHCI[@]}")
    num "firnc1: der Sticklauf beendet sich selbst" "$rc" eq 21
    for f in ready msc bsize blocks hostok wrote reread afterread afteropen done; do
        a=$(wert "$S" "$f"); b=$(wert "$TMPD/stick1.txt" "$f")
        if [ -n "$a" ] && [ "$a" = "$b" ]; then ok "firnc1 misst dasselbe: $f = $a"
        else bad "firnc1: $f = ${b:-missing}, firnc0 said ${a:-missing}"; fi
    done
else
    bad "firnc1 built no kernel -- eleven promises fall away"
fi

echo
echo "K17: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
