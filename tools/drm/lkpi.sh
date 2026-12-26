#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -uo pipefail
cd "$(dirname "$0")/../.."
export FIRNLIB="${FIRNLIB:-$(pwd)/lib}"
. tools/lib/firnenv.sh
. tools/lib/tmpdir.sh
. compat/linuxkpi/flags.sh
. compat/linuxkpi/drmobjs.sh
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$*"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$*"; }
has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is there" || ok "$3"; }
D=$(mktemp -d); osum_tmp_guard "" "$D"
fin() { [ -n "${DRM_OUT:-}" ] && mkdir -p "$DRM_OUT" && cp "$D"/*.klar "$D"/*.ppm "$DRM_OUT"/ 2>/dev/null; echo "DRM-LKPI-GATE: $pass passed, $fail failed"; [ "$fail" -eq 0 ]; exit $?; }
QEMU=${QEMU_X86:-qemu-system-x86_64}
KVM=(); [ -w /dev/kvm ] && KVM=(-accel kvm -cpu host)
SCREEN="python3 -I compat/linuxkpi/hosttest/screen.py"
B="$D/b"
export LKPI_TREE; LKPI_TREE=$(lkpi_drm_tree "$D" 2> "$D/fetch.txt") || { bad "fetch drmtree"; tail -3 "$D/fetch.txt"; fin; }
LKPI_BASE_OBJS="$D/base" bash compat/linuxkpi/build.sh "$B" > "$D/build.txt" 2>&1 && ok "shim and bochs driver build" || { bad "build"; tail -5 "$D/build.txt"; fin; }
if [ -n "${KERNEL:-}" ]; then cp "$KERNEL" "$D/k.img"; ok "kernel supplied"; else
    bash tools/build-kernel.sh "$D/k.img" --stufe 0 > "$D/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.txt"; fin; }
fi
musl-gcc -static -O2 -o "$D/t_drm" tools/drm/t_drm.c 2> "$D/cc.txt" && ok "test program builds" || { bad "test program"; head -5 "$D/cc.txt"; fin; }
mkdir -p "$D/bin"
bash tools/sync/build.sh "$D/bin" 0 sh cat sleep > "$D/p.txt" 2>&1 && ok "shell builds" || { bad "shell"; head -5 "$D/p.txt"; fin; }
# Installed packages bind a few seconds after boot.
printf 'sleep 10\ncat /proc/gpu\n/bin/t_drm alt\n' > "$D/s.sh"
PKG=$(bash compat/linuxkpi/pack.sh bochs "$B/linuxkpi.omod" "$B/bochs_drv.omod" "$D/pk" 2> "$D/pack.txt")
[ -d "$PKG" ] && ok "store package built" || { bad "package"; fin; }
# mutant_pkg <dir> <file below shim/> <sed expression>: the bochs package on a changed base module.
mutant_pkg() {
    lkpi_drm_setup bochs compat/linuxkpi/shim "$LKPI_TREE" "$D/stage"
    lkpi_drm_mutant "$1" "$D/base" "$2" "$3" || return 1
    lkpi_drm_link_base "$1/objs" "$1/linuxkpi.o" || return 1
    python3 -I tools/module/mkomod.py build "$1/linuxkpi.o" "$1/linuxkpi.omod" --name linuxkpi --abi 1 > /dev/null || return 1
    bash compat/linuxkpi/pack.sh bochs "$1/linuxkpi.omod" "$B/bochs_drv.omod" "$1/pk"
}
# lkpi-i915 on QEMU's pci-testdev under a Kaby Lake id: a display driver whose probe cannot work.
failing_i915_pkg() {
    local fw
    fw=$(bash compat/linuxkpi/fetch.sh fw-i915-kbl-dmc "$D/fw") || return 1
    LKPI_FW_FILES="$fw" LKPI_TEST_PCI_ID=0x8086,0x5916,0x030000 LKPI_BASE_OBJS="$D/base" \
        bash compat/linuxkpi/build.sh "$D/i915" i915 > "$D/i915.txt" 2>&1 || { tail -5 "$D/i915.txt"; return 1; }
    python3 -I tools/drvstore/mkpkg.py build "$D/pk-i915" --name lkpi-i915 --module "$D/i915/i915_drv.omod" \
        --requires "$D/i915/linuxkpi.omod" --tier compat --rank 5 --rights pci-cfg,mmio,irq,dma,fw \
        --match "pci 1b36:0005" --fw "$(cat "$D/i915/i915_drv.fw")" > /dev/null
}
# The preferred mode in the EDID of QEMU's bochs-display.
MODE=1280x800
PKG_NB=$(mutant_pkg "$D/sm" drmrt/kms_client.c 's/kms->attached = k_panel_attach(.*) != 0;/kms->attached = false;/' 2> "$D/nb.txt" | tail -1)
[ -d "$PKG_NB" ] && ok "counter-proof package built (shim that keeps its buffer to itself)" || { bad "counter-proof package"; tail -3 "$D/nb.txt"; fin; }
PKG_NC=$(mutant_pkg "$D/nc" src/pci.c 's/rc = display_hooks->claim(driver->name);/rc = 0;/' 2> "$D/nc.txt" | tail -1)
[ -d "$PKG_NC" ] && ok "counter-proof package built (shim without the display claim)" || { bad "no-claim package"; tail -3 "$D/nc.txt"; fin; }
failing_i915_pkg 2> "$D/i915-pk.txt" && I915_FW=$(find "$D/fw" -name 'kbl_dmc_*.bin') && ok "i915 package with a failing probe built" || { bad "i915 package"; tail -5 "$D/i915-pk.txt"; fin; }
printf 'tiers=native+compat\n' > "$D/conf-both"
printf 'tiers=native\n' > "$D/conf-native"

SCRIPT="$D/s.sh"
printf 'sleep 10\ncat /proc/gpu\ncat /t/hold\nsleep 60\n' > "$D/desk.sh"
echo DRM_HOLD > "$D/hold"
mkimg() {
    local name=$1 conf=$2 files="" f
    local dir="" pkg=lkpi-bochs
    case "$3" in pkg) dir=$PKG ;; nobackend) dir=$PKG_NB ;; noclaim) dir=$PKG_NC ;; i915) pkg=lkpi-i915; dir="$D/pk-i915/$pkg" ;; esac
    if [ -n "$dir" ]; then
        files="/lib/drivers/ /lib/drivers/$pkg/"
        for f in $(ls "$dir"); do files="$files /lib/drivers/$pkg/$f=$dir/$f"; done
    fi
    # The store reads firmware from /lib/firmware, where the driver feed installs it.
    [ "$3" != i915 ] || files="$files /lib/firmware/ /lib/firmware/$(basename "$I915_FW")=$I915_FW"
    bash tools/mkfsfi/mkfs.sh build "$D/d-$name.img" 20000 /lib/ \
        "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf" \
        /bin/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ "/bin/t_drm=$D/t_drm" "/bin/sh=$D/bin/sh.elf" "/bin/cat=$D/bin/cat.elf" "/bin/sleep=$D/bin/sleep.elf" /t/ "/t/s.sh=$SCRIPT" "/t/hold=$D/hold" \
        "/etc/drvstore.conf=$conf" $files > "$D/mkfs-$name.txt" 2>&1 || tail -3 "$D/mkfs-$name.txt"
}
runvm() {
    local name=$1 kargs=$2 i=0 pid
    shift 2
    timeout 170 $QEMU "${KVM[@]}" -smp 1 -kernel "$D/k.img" -m 512 \
        -append "osum vfs $kargs script=sh /t/s.sh;exit" -serial "file:$D/$name.ser" \
        -display none -no-reboot "$@" \
        -drive "file=$D/d-$name.img,format=raw,if=ide,index=0" \
        -monitor "unix:$D/$name.sock,server,nowait" -device isa-debug-exit,iobase=0xf4,iosize=0x04 > /dev/null 2>&1 &
    pid=$!
    while [ $i -lt 640 ]; do
        grep -qa "DRM_HOLD" "$D/$name.ser" 2>/dev/null && break
        kill -0 $pid 2>/dev/null || break
        sleep 0.25; i=$((i+1))
    done
    $SCREEN dump "$D/$name.sock" "$D/$name.ppm"
    if [ "$SCRIPT" = "$D/desk.sh" ]; then
        # An odd number of steps leaves the pointer in another place.
        python3 -I tools/drm/pointer.py "$D/$name.sock" 5
        $SCREEN dump "$D/$name.sock" "$D/$name.after.ppm"
        kill $pid 2>/dev/null
    fi
    wait $pid
    tr -cd '\11\12\15\40-\176' < "$D/$name.ser" > "$D/$name.klar"
}
mkimg linux "$D/conf-both" pkg
mkimg native "$D/conf-both" none
mkimg tier "$D/conf-native" pkg
mkimg nobackend "$D/conf-both" nobackend
mkimg noclaim "$D/conf-both" noclaim
mkimg failed "$D/conf-both" i915
BARE="nokbd nosched nofs"
runvm linux "$BARE" -vga none -device bochs-display
runvm native "gfx $BARE" -vga std
runvm tier "gfx $BARE" -vga std
runvm nobackend "$BARE" -vga none -device bochs-display
runvm noclaim "$BARE" -vga none -device bochs-display
runvm failed "gfx $BARE" -vga std -device pci-testdev
# The desktop is already running on the firmware's framebuffer when the Linux driver binds and changes the mode.
SCRIPT="$D/desk.sh"
DESK="gfx wm wig desk wmshell wmdauer nobootterm nopuls"
mkimg desktop "$D/conf-both" pkg
mkimg dark "$D/conf-both" nobackend
runvm desktop "$DESK" -vga std
runvm dark "$DESK" -vga std

T="open_card0 version cap_dumb getresources getconnector create_dumb map_dumb mmap addfb2 fstat_rdev getresources_fbs setcrtc getcrtc"
for v in linux native tier failed; do
    for t in $T; do
        line=$(grep -a "^T t_drm\.$t " "$D/$v.klar" | tail -1)
        case "$line" in *" PASS"*) ok "$v: $t" ;; *) bad "$v: $t: ${line:-no line}" ;; esac
    done
    has "$D/$v.klar" "DRM_DONE" "$v: test ran to the end"
    hasnot "$D/$v.klar" "EXCEPTION" "$v: no kernel exception"
    q=$(python3 -I tools/drm/quadrants.py "$D/$v.ppm" alt 2>&1)
    case "$q" in "quadrants ok"*) ok "$v: screendump shows the four colour quadrants ($q)" ;; *) bad "$v: screendump: $q" ;; esac
done
has "$D/linux.klar" "lkpi: modeset $MODE ok" "linux: Linux bochs driver set the mode through the shim"
has "$D/linux.klar" "lkpi: panel attached" "linux: the kernel took the driver's buffer as its panel"
has "$D/linux.klar" "DRM_MODE $MODE" "linux: /dev/dri reports the Linux driver's mode"
hasnot "$D/native.klar" "lkpi: panel attached" "native counter-proof: no Linux panel without the package"
hasnot "$D/tier.klar" "lkpi: panel attached" "tier counter-proof: tiers=native keeps the package out"
has "$D/tier.klar" "drvstore: pkg lkpi-bochs rejected 26" "tier counter-proof: compat package rejected by tier policy"
has "$D/nobackend.klar" "lkpi: modeset $MODE ok" "nobackend counter-proof: Linux driver still binds and sets its mode"
hasnot "$D/nobackend.klar" "lkpi: panel attached" "nobackend counter-proof: no panel attached"
q=$(python3 -I tools/drm/quadrants.py "$D/nobackend.ppm" alt 2>&1)
case "$q" in "quadrants ok"*) bad "nobackend counter-proof: picture shown without a backend" ;; *) ok "nobackend counter-proof: /dev/dri shows no picture" ;; esac
line=$(grep -a "^T t_drm.getresources " "$D/nobackend.klar" | tail -1)
case "$line" in *" PASS"*) bad "nobackend counter-proof: getresources passes" ;; *) ok "nobackend counter-proof: getresources refused" ;; esac

# /proc/gpu owner= names who paints the boot display.
owner() { grep -a "^owner=" "$D/$1.klar" | tail -1 | tr -d '\r'; }
for v in "linux bochs-drm" "desktop bochs-drm" "native kernel" "tier kernel" "nobackend kernel" "failed kernel"; do
    set -- $v
    [ "$(owner "$1")" = "owner=$2" ] && ok "$1: owner=$2" || bad "$1: expected owner=$2, got '$(owner "$1")'"
done
[ "$(owner noclaim)" = "owner=kernel" ] && ok "counter-proof: without the claim the Linux driver is not named owner" \
    || bad "no-claim counter-proof: '$(owner noclaim)'"
# The running desktop moves to the driver's buffer, follows its mode and keeps painting there.
has "$D/desktop.klar" "lkpi: panel attached" "desktop: panel attached under the running desktop"
hasnot "$D/desktop.klar" "EXCEPTION" "desktop: no kernel exception"
q=$(python3 -I tools/drm/desktop.py "$D/desktop.ppm" "$D/desktop.after.ppm" "$MODE" 2>&1) && ok "desktop: $q" || bad "desktop: $q"
has "$D/dark.klar" "lkpi: modeset $MODE ok" "dark counter-proof: the driver sets its mode and keeps the buffer to itself"
hasnot "$D/dark.klar" "lkpi: panel attached" "dark counter-proof: no panel attached"
has "$D/dark.klar" "display takeover failed, locking and restarting" "dark: a driver that takes the display and shows nothing is locked and the machine restarts"
hasnot "$D/desktop.klar" "display takeover failed" "desktop: a driver that shows the desktop is left alone"
has "$D/failed.klar" "lkpi: firmware 1 of 1 pinned files served" "failed: the store served the pinned DMC"
has "$D/failed.klar" "lkpi: display claim for i915 granted" "failed: i915 claimed the display before its probe"
has "$D/failed.klar" "lkpi: i915: probe failed" "failed: the probe fails on the stand-in device"
has "$D/failed.klar" "lkpi: display released" "failed: the claim is given back"
fin
