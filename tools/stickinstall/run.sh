#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#   [STICK_IMG=<stick of this tree, built when missing>] [STICK_BEFORE_IMG=<no kernel copy>] [CASES="1 2 3 4 6"] [SAVE_DIR=<dir>] bash tools/stickinstall/run.sh
#   Boots the real stick through OVMF (xHCI, a decoy stick listed first), runs the GUI installer on a SATA disk
#   that carries a half installation (whole disk) or a sealed Osum partition without kernel (reinstall; the installer
#   does not offer a pending partition as a reinstall target), then boots that disk.
#   1 default entry (no modfs) whole disk   2 default entry, reinstall on the Osum partition
#   3 modfs entry whole disk                4 modfs entry, reinstall on the Osum partition
#   6 modfs entry, the stick is unplugged before the installer starts (Dell: boot stick unreadable): must still install
#   7 counter-proof of 6: STICK_BEFORE_IMG (no kernel copy in the root) fails with reason 9
#   9 whole-disk install, boot it, then a second install over the finished installation (reuse), boot again
#   10 whole-disk install while the target disk crawls for STALL_S seconds during the copy: the hang detector must not reset the box
#      (STALL_TARGET=disk|stick STALL_S STALL_AFTER_S STALL_BPS apply to any case; STICK_BPS, DISK_THROTTLE, DISK_MIB, MEM_MB shape the hardware)
#   11 whole-disk install while the boot stick is pulled during the copy and plugged back STALL_S seconds later (STALL_TARGET=unplug); only the copy step is judged: later steps read /boot from the lost root
#   12 universal stick, account typed WITHOUT a password: the installed disk has exactly root + that account, an empty shadow field,
#      autologin, no installer pin, jarvisd and its enrollment token (ACCOUNT_EXPECT=nopass); boots to the autologin
#   13 same with a password: hash in shadow, no autologin, the login screen is shown (ACCOUNT_EXPECT=pass)
#   15 same as 13 on a test stick (root on the stick, STICK_PERSONAL_IMG): the typed account must reach the disk although ram0 is the kept RAM module
#   16 universal stick, plain live boot (no installer app): signs root in without a login screen, jarvisd runs
#   14 counter-proof of 12: STICK_BEFORE_IMG (installer before the ram0 dirty-block fix) installs the stick's own account instead (ACCOUNT_EXPECT=old)
#   8 STICK_NOCOPY_IMG (built from this tree with BOOT_KERNEL_COPY=0), same setup as 7: the failure names the boot stick search
set -uo pipefail
cd "$(dirname "$0")/../.."
CASES=${CASES:-1 2 3 4 6 7 8 9 12 13 14 15 16}
STICK_BEFORE_IMG=${STICK_BEFORE_IMG:-}
STICK_NOCOPY_IMG=${STICK_NOCOPY_IMG:-}
STICK_PERSONAL_IMG=${STICK_PERSONAL_IMG:-}
UNPLUG=
GUI_USER=${GUI_USER:-tester}
GUI_NAME=${GUI_NAME:-admin}
GUI_PW=${GUI_PW-abcde}
INSTALL_WAIT=${INSTALL_WAIT:-900}
BOOT_WAIT=${BOOT_WAIT:-240}
DISK_MIB=${DISK_MIB:-2048}
MEM_MB=${MEM_MB:-2048}
DISK_THROTTLE=${DISK_THROTTLE:-}
STICK_BPS=${STICK_BPS:-0}
STALL_TARGET=${STALL_TARGET:-}
STALL_S=${STALL_S:-30}
STALL_AFTER_S=${STALL_AFTER_S:-20}
STALL_BPS=${STALL_BPS:-500}
ACCOUNT_EXPECT=${ACCOUNT_EXPECT:-}
. tools/stickinstall/target.sh
[ "$STALL_TARGET" = stick ] && [ "$STICK_BPS" = 0 ] && STICK_BPS=1000000000
OVMF_CODE=/usr/share/OVMF/OVMF_CODE_4M.fd
OVMF_VARS=/usr/share/OVMF/OVMF_VARS_4M.fd
ESP_OFFSET=1048576
INSTALLER_WORDS="osum vfs gfx wm wig wmhold wmdauer wighalt=3000 usb hidgen nosched noproc nofs lang=de uiscale=1"
for tool in qemu-system-x86_64 sgdisk mcopy python3; do
    command -v "$tool" > /dev/null 2>&1 || { echo "STICKINSTALL: skipped, $tool missing"; exit 0; }
done
pass=0; fail=0
ok()  { echo "  OK    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }
D=$(mktemp -d)
QP=
trap 'kill $QP 2>/dev/null; rm -rf "$D"' EXIT
. tools/lib/stick-img.sh
need_stick_img "$D" universal || exit 1
KVM=(); [ -w /dev/kvm ] && KVM=(-accel kvm -cpu host)
use_case() { case " $CASES " in *" $1 "*) return 0;; esac; return 1; }
mon() { printf '%s\n' "$@" > "$D/m.txt"; python3 tools/wm/monitor.py "$D/mon" "$D/m.txt" > "$D/m.log" 2>&1; }
click() { python3 tools/themestore/click.py "$1" > "$D/c.txt"; python3 tools/wm/monitor.py "$D/mon" "$D/c.txt" > "$D/c.log" 2>&1; sleep 1; }
keys() { local k; for k in "$@"; do mon "sendkey $k"; sleep 0.35; done; sleep 1; }
typed() { local s=$1 i; for ((i = 0; i < ${#s}; i++)); do keys "${s:i:1}"; done; }
last() { grep -a 'installer: account ks=' "$D/ser.txt" | tail -1 | sed 's/.*account //'; }
rect_center() { # kind index(p = last)
    grep -aoE "installer: rect id=[0-9]+ kind=$1 x=[0-9]+ y=[0-9]+ w=[0-9]+ h=[0-9]+" "$D/ser.txt" | { if [ "$2" = last ]; then tail -1; else sed -n "${2}p"; fi; } \
        | awk '{ split($5,a,"="); split($6,b,"="); split($7,c,"="); split($8,d,"="); printf "%d,%d", 42 + a[2] + c[2]/2, 62 + b[2] + d[2]/2 }'
}
wait_ser() { # pattern seconds
    local t=0
    while [ "$t" -lt "$2" ]; do
        grep -aq "$1" "$D/ser.txt" 2>/dev/null && return 0
        kill -0 "$QP" 2>/dev/null || return 1
        sleep 1; t=$((t+1))
    done
    return 1
}

make_stick() { # source out entry(default|modfs) way(whole|reuse|again)
    cp --reflink=auto "$1" "$2"
    local words=$INSTALLER_WORDS app="wigapp=/bin/su,$GUI_USER,-c,/bin/installer"
    case "$4" in reuse|again) app="$app,reuse";; esac
    [ "$3" = modfs ] && words="modfs $words"
    for f in osboot.cfg; do
        mcopy -i "$2@@$ESP_OFFSET" "::/$f" "$D/cfg"
        python3 -I tools/stickinstall/setcmdline.py "$D/cfg" "$words $app"
        mcopy -o -i "$2@@$ESP_OFFSET" "$D/cfg" "::/$f"
    done
}

make_target() { # out way
    if [ "$2" = again ]; then
        cp --reflink=auto "$D/finished.img" "$1"
        return
    fi
    cp --reflink=auto "$STICK_IMG" "$1"
    sgdisk -G -u 1:R -u 2:R "$1" > /dev/null 2>&1
    MTOOLS_SKIP_CHECK=1 mdel -i "$1@@$ESP_OFFSET" ::/osum.mb
    if [ "$2" = whole ]; then
        python3 -I tools/stickroot/mkvariants.py pending "$1"
        dd if=/dev/null of="$1" bs=1M seek="$DISK_MIB" 2> /dev/null
        sgdisk -e "$1" > /dev/null 2>&1
    else
        python3 -I tools/stickroot/mkvariants.py osum "$1"
    fi
}

qemu_run() {
    rm -f "$D/ser.txt" "$D/mon"
    cp "$OVMF_VARS" "$D/vars.fd"
    qemu-system-x86_64 -machine q35 "${KVM[@]}" -smp 4 -m "$MEM_MB" \
        -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" -drive "if=pflash,format=raw,file=$D/vars.fd" \
        -serial "file:$D/ser.txt" -monitor "unix:$D/mon,server,nowait" -display none -no-reboot \
        -device VGA,edid=on,xres=1280,yres=800,vgamem_mb=32 "$@" > "$D/q.log" 2>&1 &
    QP=$!
}

stop() {
    [ -n "${SAVE_DIR:-}" ] && { mkdir -p "$SAVE_DIR"; cp "$D/ser.txt" "$SAVE_DIR/$1-ser.txt"; }
    mon "quit"; sleep 1; kill $QP 2>/dev/null; wait $QP 2>/dev/null; QP=
}

stall_copy() { # throttles the target disk or the stick to a crawl while step 3 copies, then releases it
    wait_ser 'installer: step=3' 900 || return
    sleep "$STALL_AFTER_S"
    echo "        stall: $STALL_TARGET for ${STALL_S}s (crawl rate $STALL_BPS B/s)"
    mon "screendump $D/copy.ppm"
    [ -n "${SAVE_DIR:-}" ] && { mkdir -p "$SAVE_DIR"; sleep 1; cp "$D/copy.ppm" "$SAVE_DIR/copy-before-stall.ppm" 2> /dev/null; }
    case "$STALL_TARGET" in
        disk)  mon "block_set_io_throttle hd0 $STALL_BPS 0 0 0 0 0" ;;
        stick) mon "qom-set tg0 x-bps-total $STALL_BPS" ;;
        unplug) mon "device_del stickdev" ;;
    esac
    sleep "$STALL_S"
    kill -0 "$QP" 2>/dev/null || { echo "        stall: the VM is gone (reset or exit) during the stall"; return; }
    case "$STALL_TARGET" in
        disk)  mon "block_set_io_throttle hd0 0 0 0 0 0 0" ;;
        stick) mon "qom-set tg0 x-bps-total 1000000000" ;;
        unplug) mon "device_add usb-storage,id=stickdev,bus=xh1.0,drive=sb" ;;
    esac
    echo "        stall: released"
}

drive_installer() { # way
    wait_ser 'installer: ready' 400 || { bad "installer window never came up"; return 1; }
    sleep 4
    [ -n "$UNPLUG" ] && { mon "device_del stickdev"; sleep 3; }
    click "$(rect_center 4 1)"; typed "$GUI_NAME"
    if [ -n "$GUI_PW" ]; then
        click "$(rect_center 4 4)"; typed "$GUI_PW"
        click "$(rect_center 4 5)"; typed "$GUI_PW"
    fi
    case "$(last)" in *"go=1") ok "account typed, install button on";; *) bad "account state: '$(last)'";; esac
    click "$(rect_center 2 last)"
    [ -n "$STALL_TARGET" ] && stall_copy &
    if [ "$1" = reuse ] || [ "$1" = again ]; then
        wait_ser 'installer: ask=4' 60 && keys ret
    else
        wait_ser 'installer: ask=1' 60 && keys ret
        wait_ser 'installer: ask=2' 60 && keys ret
    fi
    wait_ser 'installer: done\|installer: ERROR' "$INSTALL_WAIT"
    sleep 3
    grep -a 'installer:' "$D/ser.txt" | tail -4 | sed 's/^/        /'
}

account_checks() { # name; judges the account, the installer entry and jarvisd on the installed disk
    local n=$1 part="$D/root.part" passwd shadow names field listing taskbar f
    target_root_partition "$D/target.img" "$part" || { bad "$n: installed root partition not readable"; return; }
    passwd=$(target_file "$part" /etc/passwd); shadow=$(target_file "$part" /etc/shadow)
    listing=$(target_list "$part"); taskbar=$(target_file "$part" /etc/taskbar.conf)
    names=$(printf '%s\n' "$passwd" | cut -d: -f1 | sort | tr '\n' ' ')
    field=$(printf '%s\n' "$shadow" | awk -F: -v u="$GUI_NAME" '$1 == u {print $2}')
    case "$ACCOUNT_EXPECT" in
        old)
            case "$names" in *tester*) ok "$n: old installer ignored the typed account ($names)";; *) bad "$n: old installer did not keep the stick account ($names)";; esac ;;
        nopass|pass)
            [ "$names" = "$GUI_NAME root " ] && ok "$n: exactly root and $GUI_NAME in /etc/passwd" || bad "$n: accounts are '$names'"
            if [ "$ACCOUNT_EXPECT" = nopass ]; then
                [ -z "$field" ] && ok "$n: empty shadow field" || bad "$n: shadow field not empty"
                [ "$(target_file "$part" /etc/autologin | tr -d '\r\n')" = "$GUI_NAME" ] && ok "$n: autologin names $GUI_NAME" || bad "$n: no autologin for $GUI_NAME"
            else
                case "$field" in '$osum1$'*) ok "$n: password hash in shadow";; *) bad "$n: shadow field '$field'";; esac
                grep -q '^/etc/autologin ' <<< "$listing" && bad "$n: autologin present" || ok "$n: no autologin"
            fi
            grep -q '^/etc/installed ' <<< "$listing" && ok "$n: /etc/installed marks the disk" || bad "$n: /etc/installed missing"
            grep -q '^pins=.*installer' <<< "$taskbar" && bad "$n: installer still pinned in the taskbar" || ok "$n: installer not pinned in the taskbar"
            for f in /apps/jarvisd.osp/bin/jarvisd /apps/jarvisd.osp/bin/jarvisctl /etc/jarvis/enroll.token; do
                grep -q "^$f " <<< "$listing" && ok "$n: $f on the disk" || bad "$n: $f missing on the disk"
            done ;;
    esac
    rm -f "$part"
}

boot_expectations() { # name
    case "$ACCOUNT_EXPECT" in
        nopass) wait_ser "glogin: autologin $GUI_NAME" 240 && ok "$1: installed disk signs $GUI_NAME in without a password" || bad "$1: no autologin on the installed disk" ;;
        pass)
            wait_ser 'glogin: rect id=' 240 && ok "$1: login screen shown" || bad "$1: no login screen"
            grep -aq 'glogin: autologin' "$D/ser.txt" && bad "$1: signed in automatically" ;;
    esac
    case "$ACCOUNT_EXPECT" in nopass|pass) wait_ser 'jarvisd: supervisor started' 240 && ok "$1: jarvisd runs on the installed disk" || bad "$1: jarvisd not running on the installed disk" ;; esac
}

live_boot_case() { # stick image
    cp --reflink=auto "$1" "$D/live.img"
    qemu_run -blockdev "driver=file,node-name=lf,filename=$D/live.img" -blockdev "driver=raw,node-name=lr,file=lf" \
        -device qemu-xhci,id=xh1 -device usb-storage,bus=xh1.0,drive=lr,bootindex=0 -device usb-kbd,bus=xh1.0
    wait_ser 'glogin: autologin root' "$BOOT_WAIT" && ok "live: root signed in without a login screen" || bad "live: no autologin of root"
    grep -aq 'glogin: rect id=' "$D/ser.txt" && bad "live: a login screen was built"
    wait_ser 'jarvisd: supervisor started' "$BOOT_WAIT" && ok "live: jarvisd runs" || bad "live: jarvisd not running"
    stop live
}

boot_disk() {
    qemu_run -drive "if=none,id=hd0,file=$D/target.img,format=raw" -device ich9-ahci,id=ahci0 \
        -device ide-hd,drive=hd0,bus=ahci0.0,bootindex=0 -device qemu-xhci -device usb-kbd
    wait_ser 'osum: mount=' "$BOOT_WAIT" && ok "$1: installed disk boots to a mounted root" || bad "$1: installed disk did not boot"
    boot_expectations "$1"
    stop "$1-disk"
}

install_case() { # name stick entry way decoy(yes|no)
    local name=$1 stick=$2 entry=$3 way=$4 DECOY_ARGS=() STICK_THROTTLE_ARGS=()
    if [ "$STICK_BPS" != 0 ]; then
        STICK_THROTTLE_ARGS=(-object "throttle-group,id=tg0,x-bps-total=$STICK_BPS" -blockdev "driver=throttle,node-name=sb,throttle-group=tg0,file=sr")
    else
        STICK_THROTTLE_ARGS=(-blockdev "driver=raw,node-name=sb,file=sr")
    fi
    [ "${5:-yes}" = yes ] && DECOY_ARGS=(-device usb-storage,bus=xh1.0,drive=db)
    make_stick "$stick" "$D/stick.img" "$entry" "$way"
    make_target "$D/target.img" "$way"
    qemu_run \
        -blockdev "driver=file,node-name=sf,filename=$D/stick.img" -blockdev "driver=raw,node-name=sr,file=sf" "${STICK_THROTTLE_ARGS[@]}" \
        -blockdev "driver=file,node-name=df,filename=$D/decoy.img" -blockdev "driver=raw,node-name=db,file=df" \
        -device qemu-xhci,id=xh1 "${DECOY_ARGS[@]}" \
        -device usb-storage,id=stickdev,bus=xh1.0,drive=sb,bootindex=0 -device usb-kbd,bus=xh1.0 \
        -device ich9-ahci,id=ahci0 -drive "if=none,id=hd0,file=$D/target.img,format=raw$DISK_THROTTLE" -device ide-hd,drive=hd0,bus=ahci0.0
    drive_installer "$way"
    if [ "${name#old-}" != "$name" ]; then
        grep -aq 'installer: reason=' "$D/ser.txt" && ok "$name: old stick fails ($(grep -a 'installer: reason=' "$D/ser.txt" | head -1))" || bad "$name: old stick did not fail"
        [ "$name" = old-nocopy ] && { grep -aqE 'installer: seen want [0-9a-f]{32}: ' "$D/ser.txt" && ok "$name: failure names the boot stick search ($(grep -a 'installer: seen ' "$D/ser.txt" | head -1 | cut -c1-160))" || bad "$name: failure text has no boot stick search"; grep -aq 'installer: sources /boot/osum.mb open ' "$D/ser.txt" && grep -aq 'installer: build Osum ' "$D/ser.txt" && ok "$name: failure lists the kernel sources tried and the build ($(grep -a 'installer: sources ' "$D/ser.txt" | head -1 | cut -c1-200))" || bad "$name: no sources/build line"; }
        stop "$name-install"
        return
    fi
    if [ "$name" = unplug-copy ]; then
        grep -aq 'installer: step=4 1000' "$D/ser.txt" && ok "$name: the copy survived the stick dropping out" || bad "$name: the copy did not finish ($(grep -a 'installer: reason=' "$D/ser.txt" | head -1))"
        grep -aq 'installer: reason=11 ' "$D/ser.txt" && bad "$name: the copy failed reading the source"
        stop "$name-install"
        return
    fi
    grep -aq 'installer: done' "$D/ser.txt" && ok "$name: installer finished" || bad "$name: installer did not finish"
    grep -aq 'hang: resetting the box' "$D/ser.txt" && bad "$name: the hang detector reset the box"
    grep -aq 'installer: reason=' "$D/ser.txt" && bad "$name: failure reason: $(grep -a 'installer: reason=' "$D/ser.txt" | head -1)"
    stop "$name-install"
    if mdir -/ -i "$D/target.img@@$ESP_OFFSET" :: 2>/dev/null | grep -qi 'limine'; then
        bad "$name: a Limine file is on the installed EFI partition"
    else
        ok "$name: no Limine file on the installed EFI partition"
    fi
    [ -n "$ACCOUNT_EXPECT" ] && account_checks "$name"
    mcopy -i "$D/target.img@@$ESP_OFFSET" ::osboot.cfg "$D/target.cfg" 2>/dev/null
    grep -q '^lang [a-z][a-z]\r\?$' "$D/target.cfg" && ok "$name: installed osboot.cfg carries the boot menu language" || bad "$name: no lang line in the installed osboot.cfg"
    boot_disk "$name"
    [ "$way" = whole ] && cp --reflink=auto "$D/target.img" "$D/finished.img"
}

head -c $((64 * 1024 * 1024)) /dev/zero > "$D/decoy.img"

use_case 1 && { echo "== 1. default entry (RAM copy module, no modfs): whole disk =="; install_case default-whole "$STICK_IMG" default whole; }
use_case 2 && { echo "== 2. default entry: reinstall on the Osum partition =="; install_case default-reuse "$STICK_IMG" default reuse; }
use_case 3 && { echo "== 3. modfs entry: whole disk =="; install_case modfs-whole "$STICK_IMG" modfs whole; }
use_case 4 && { echo "== 4. modfs entry: reinstall on the Osum partition =="; install_case modfs-reuse "$STICK_IMG" modfs reuse; }
if use_case 9; then
    echo "== 9. second install over a finished, booted installation =="
    install_case first-whole "$STICK_IMG" default whole
    install_case second-again "$STICK_IMG" default again
fi
if use_case 10; then
    echo "== 10. whole-disk install while the target disk crawls during the copy =="
    STALL_TARGET=disk STALL_AFTER_S=3 DISK_THROTTLE=",throttling.iops-total=3000,throttling.bps-total=104857600" install_case stall-whole "$STICK_IMG" default whole
fi
if use_case 11; then
    echo "== 11. whole-disk install while the boot stick drops out during the copy =="
    STALL_TARGET=unplug STALL_AFTER_S=2 STALL_S=3 DISK_THROTTLE=",throttling.bps-total=20971520" install_case unplug-copy "$STICK_IMG" default whole
fi
if use_case 12; then
    echo "== 12. universal stick: account without a password =="
    ACCOUNT_EXPECT=nopass GUI_PW= GUI_USER=root install_case account-nopass "$STICK_IMG" default whole
fi
if use_case 13; then
    echo "== 13. universal stick: account with a password =="
    ACCOUNT_EXPECT=pass GUI_USER=root install_case account-pass "$STICK_IMG" default whole
fi
if use_case 16; then
    echo "== 16. universal stick, live boot =="
    live_boot_case "$STICK_IMG"
fi
if use_case 15 && [ -n "$STICK_PERSONAL_IMG" ]; then
    echo "== 15. test stick (root on the stick): the typed account reaches the disk =="
    ACCOUNT_EXPECT=pass GUI_USER=tester install_case account-personal "$STICK_PERSONAL_IMG" default whole
fi
if use_case 14 && [ -n "$STICK_BEFORE_IMG" ]; then
    echo "== 14. counter-proof: installer before the ram0 dirty-block fix =="
    ACCOUNT_EXPECT=old GUI_USER=tester install_case prev-account "$STICK_BEFORE_IMG" default whole
fi
if use_case 6; then
    echo "== 6. modfs entry, stick unplugged before the installer starts =="
    UNPLUG=1 install_case unplug-whole "$STICK_IMG" modfs whole
fi
if use_case 7 && [ -n "$STICK_BEFORE_IMG" ]; then
    echo "== 7. counter-proof: no kernel copy in the root, stick unplugged =="
    UNPLUG=1 install_case old-unplug "$STICK_BEFORE_IMG" modfs whole
fi
if use_case 8 && [ -n "$STICK_NOCOPY_IMG" ]; then
    echo "== 8. no kernel copy in the root (this tree), stick unplugged: the failure names the boot stick search =="
    UNPLUG=1 install_case old-nocopy "$STICK_NOCOPY_IMG" modfs whole
fi
echo "STICKINSTALL: $pass ok, $fail fail"
[ "$fail" = 0 ]
