#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/tetherinst/run.sh -- gate: USB tethering on an INSTALLED system.
#
#   [BAU=<dir from tools/usbimg/build.sh with BOOT_KERNEL_COPY=1>] [CASES="live installed slow"] bash tools/tetherinst/run.sh
#
# Installs the image next to a foreign GPT disk (dualcli, as the installer does beside Windows), then boots it
# from NVMe under OVMF (q35, xHCI) and plugs an Android RNDIS gadget (tools/usbredir/usbdev.py) in AFTER boot.
# CASES: live = the stick itself as USB storage, installed = the NVMe disk, slow = installed + a gadget that
# answers INITIALIZE after 1500 ms. Each case must bind driver rndis, reach `rndis link up` and a DHCP lease.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/brand-env.sh
. tools/lib/qemu.sh
export FIRNLIB="$(pwd)/lib"
CASES=${CASES:-live installed slow}
BOOT_WAIT=${BOOT_WAIT:-300}
LINK_WAIT=${LINK_WAIT:-120}
DISK_MIB=${DISK_MIB:-400}
OVMF_CODE=/usr/share/OVMF/OVMF_CODE_4M.fd
OVMF_VARS=/usr/share/OVMF/OVMF_VARS_4M.fd
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
for tool in qemu-system-x86_64 sgdisk mcopy python3; do
    command -v "$tool" > /dev/null 2>&1 || { echo "TETHERINST: skipped, $tool missing"; exit 0; }
done
T=$(mktemp -d); OUT=$T
PIDS=()
cleanup() {
    local p
    for p in "${PIDS[@]}"; do kill "$p" 2> /dev/null; done
    rm -rf "$T"
}
trap cleanup EXIT
KVM=(); [ -w /dev/kvm ] && KVM=(-accel kvm -cpu host)

if [ -z "${BAU:-}" ]; then
    BAU=$T/bau
    BOOT_KERNEL_COPY=1 IMAGE_PROFILE=personal JARVIS_CONF=assets/jarvis/rechte-hp.conf \
        bash tools/usbimg/build.sh "$BAU" > "$T/bau.log" 2>&1 || { tail -5 "$T/bau.log"; echo "TETHERINST: image build failed"; exit 1; }
fi
STICK=$(ls "$BAU"/*usb*.img | head -1)

wait_text() { # file pattern seconds pid
    local t=0
    while [ "$t" -lt "$3" ]; do
        grep -aq -- "$2" "$1" 2> /dev/null && return 0
        kill -0 "$4" 2> /dev/null || return 1
        sleep 1; t=$((t+1))
    done
    return 1
}

install_disk() {
    bash tools/dual/fremdplatte.sh "$T/win.img" "$DISK_MIB" > /dev/null || return 1
    . tools/dual/lib-cli.sh
    lauf "$T/win.img" "dualcli /dev/hdb --source /dev/hda --yes --name hdb" "$T/inst.txt"
    grep -aq 'dual: done' "$T/inst.txt" || return 1
    use_installer_cmdline
}

# dualcli is the CLI test tool and writes the minimal s_cmd_cli words; the GUI installer writes s_cmd_installer.
use_installer_cmdline() {
    local words esp_start
    words=$(sed -n 's/^static mut s_cmd_installer: \[u8; [0-9]*\] = "\(.*\)\\0"$/\1/p' kernel/user/bootcfg.fi)
    [ -n "$words" ] || return 1
    esp_start=$(sgdisk -i 1 "$T/win.img" | sed -n 's/First sector: \([0-9]*\).*/\1/p')
    mcopy -i "$T/win.img@@$((esp_start * 512))" ::/osboot.cfg "$T/osboot.cfg" || return 1
    python3 -I tools/stickinstall/setcmdline.py "$T/osboot.cfg" "$words" || return 1
    mcopy -o -i "$T/win.img@@$((esp_start * 512))" "$T/osboot.cfg" ::/osboot.cfg
}

start_gadget() { # name extra-gadget-args...
    local n=$1 p=$((47000 + ($$ % 400) * 4)); shift
    qemu-system-x86_64 -M none -nodefaults -display none \
        -netdev user,id=u0,net=192.168.42.0/24,host=192.168.42.129,dhcpstart=192.168.42.100 \
        -netdev hubport,id=hp0,hubid=7,netdev=u0 \
        -netdev "dgram,id=s0,local.type=inet,local.host=127.0.0.1,local.port=$p,remote.type=inet,remote.host=127.0.0.1,remote.port=$((p+1))" \
        -netdev hubport,id=hp1,hubid=7,netdev=s0 > /dev/null 2>&1 &
    PIDS+=($!)
    sleep 1
    python3 -I tools/usbredir/usbdev.py --sock "$T/$n.sock" --profile android-rndis --net-local $((p+1)) --net-remote "$p" \
        --trigger "$T/$n.trig" --log "$T/$n.gadget" --max-secs 400 "$@" &
    PIDS+=($!)
}

chk() { grep -aq -- "$3" "$T/$1.klar" && ok "$1: $2" || bad "$1: $2 (missing: $3)"; }

boot_case() { # name boot-device-args... (gadget args via GADGET_ARGS)
    local n=$1; shift
    rm -f "$T/$n.ser" "$T/$n.trig"
    cp "$OVMF_VARS" "$T/$n.vars"
    start_gadget "$n" ${GADGET_ARGS:-}
    qemu-system-x86_64 -machine q35 "${KVM[@]}" -smp 2 -m 2048 \
        -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" -drive "if=pflash,format=raw,file=$T/$n.vars" \
        -serial "file:$T/$n.ser" -display none -no-reboot -nic none \
        -device VGA,edid=on,xres=1280,yres=800,vgamem_mb=32 \
        -device qemu-xhci,id=xh1 "$@" \
        -chardev "socket,id=r0,path=$T/$n.sock,server=on,wait=off" -device usb-redir,chardev=r0,bus=xh1.0 > "$T/$n.q" 2>&1 &
    local qp=$!
    PIDS+=($qp)
    wait_text "$T/$n.ser" 'osum: mount=' "$BOOT_WAIT" "$qp" && ok "$n: system booted to a mounted root" || bad "$n: system did not boot"
    sleep 10
    : > "$T/$n.trig"
    wait_text "$T/$n.ser" 'usbnet: rndis link up' "$LINK_WAIT" "$qp"
    sleep 20
    kill "$qp" 2> /dev/null; wait "$qp" 2> /dev/null
    tr -cd '\11\12\15\40-\176' < "$T/$n.ser" > "$T/$n.klar"
    chk "$n" "driver rndis bound after boot" 'driver=rndis'
    chk "$n" "RNDIS link up" 'usbnet: rndis link up'
    chk "$n" "DHCP lease over the gadget" '192\.168\.42\.100'
    grep -aq 'EXCEPTION' "$T/$n.klar" && bad "$n: kernel exception while tethering" || ok "$n: no kernel exception"
    grep -aq 'usb: rndis failed' "$T/$n.klar" && bad "$n: rndis bring-up failed" || ok "$n: rndis bring-up without failure"
    [ -n "${KEEP_DIR:-}" ] && { mkdir -p "$KEEP_DIR"; cp "$T/$n.klar" "$T/$n.gadget" "$KEEP_DIR/"; }
}

case_wanted() { [[ " $CASES " == *" $1 "* ]]; }

if case_wanted live; then
    echo "== live stick (USB storage)"
    cp --reflink=auto "$STICK" "$T/stick.img"
    boot_case live -drive "if=none,id=sd,file=$T/stick.img,format=raw" -device usb-storage,bus=xh1.0,drive=sd,bootindex=0
fi
if case_wanted installed || case_wanted slow; then
    echo "== install beside a foreign GPT disk"
    install_disk && ok "dualcli installed into the free space" || { bad "installation failed"; tail -5 "$T/inst.txt"; }
fi
if case_wanted installed; then
    echo "== installed system (NVMe)"
    boot_case installed -drive "if=none,id=nv,file=$T/win.img,format=raw" -device nvme,drive=nv,serial=tether1,bootindex=0
fi
if case_wanted slow; then
    echo "== installed system, INITIALIZE answered after 1500 ms"
    GADGET_ARGS="--rndis-init-lag-ms 1500" boot_case slow -drive "if=none,id=nv,file=$T/win.img,format=raw" -device nvme,drive=nv,serial=tether1,bootindex=0
fi
echo "TETHERINST: $pass ok, $fail fail"
[ "$fail" -eq 0 ]
