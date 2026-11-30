#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
. "$(dirname "${BASH_SOURCE[0]}")/../lib/brand-env.sh"
set -u
cd "$(dirname "$0")/../.."
. tools/bootloader/lib.sh
pass=0; fail=0
ok()  { echo "  OK    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }
[ -f "$OSB_CODE" ] && [ -f "$OSB_VARS" ] || { echo "OSBOOT: OVMF firmware missing"; exit 1; }
D=$(mktemp -d /root/abbilder/osbootgate.XXXXXX)
[ -n "${KEEP:-}" ] || trap 'rm -rf "$D"' EXIT
osb_prepare "$D" || { echo "OSBOOT: prepare failed"; exit 1; }
LOGIN="glogin: rect"

login_case() {
    local name=$1 mach=$2 bus=$3 label=$4
    echo "== $label =="
    osb_boot "$D" "$name" "$D/stick.img" "$mach" "$bus" 90 "$LOGIN"
    local t="$D/$name.txt"
    grep -aq "osboot: start " "$t" && ok "$label: osboot started the kernel" || bad "$label: no 'osboot: start' line"
    grep -aq "EXCEPTION\|kernel halted\|panic:" "$t" && bad "$label: fault: $(grep -a 'EXCEPTION\|kernel halted\|panic:' "$t" | head -1)" || ok "$label: no fault line"
    grep -aq "^smp: cpus=[0-9]*  acpi=1" "$t" && ok "$label: ACPI found via copied RSDP" || bad "$label: smp: acpi=1 missing"
    grep -aq "osum: mount=1" "$t" && ok "$label: root mounted from module" || bad "$label: osum: mount=1 missing"
    grep -aq "osboot: read [0-9]* MiB in [0-9]* ms, loader total [0-9]* ms" "$t" && ok "$label: loader timing line: $(grep -a 'osboot: read' "$t" | head -1 | tr -d '\r')" || bad "$label: loader timing line missing"
    grep -aq "osboot: gop [0-9]*x[0-9]*, modes: " "$t" && ok "$label: GOP mode logged: $(grep -a 'osboot: gop' "$t" | head -1 | tr -d '\r')" || bad "$label: GOP mode line missing"
    grep -aq "$LOGIN" "$t" && ok "$label: login screen reached (${OSB_MS} ms)" || bad "$label: login screen not reached"
    grep -aq "Boot entries" "$t" && bad "$label: menu shown without a key" || ok "$label: no menu without a key"
}

error_case() {
    local name=$1 cfg=$2 want=$3 label=$4
    echo "== counter-proof: $label =="
    osb_with_cfg "$D" "$name" "$cfg"
    OSB_TAIL=8 osb_boot "$D" "$name" "$D/$name.base" q35 ehci 40 "$want"
    rm -f "$D/$name.base"
    local t="$D/$name.txt"
    grep -aq "$want" "$t" && ok "$label: message '$want'" || bad "$label: message '$want' missing"
    grep -aq "returning to firmware" "$t" && ok "$label: returns to firmware" || bad "$label: no return to firmware"
    grep -aq "^smp: cpus\|osum: " "$t" && bad "$label: kernel started anyway" || ok "$label: kernel not started"
}

login_case eq35 q35 ehci "OVMF q35 + EHCI stick"
grep -aq "rootsel: usb -- \(WURZEL\|ROOT\)" "$D/eq35.txt" && ok "EHCI stick: root taken from the USB partition" || bad "EHCI stick: root not on USB"
login_case ex35 q35 xhci "OVMF q35 + xHCI-only stick"
grep -aq "rootsel: usb -- \(WURZEL\|ROOT\)" "$D/ex35.txt" && ok "xHCI stick: root taken from the USB partition" || bad "xHCI stick: root not on USB"
grep -aq "usb: port=[0-9]* .*driver=msc" "$D/ex35.txt" && ok "xHCI stick: mass storage bound by xHCI" || bad "xHCI stick: xHCI did not bind the stick"
login_case eide pc ide "OVMF i440fx + IDE disk"
login_case envme q35 nvme "OVMF q35 + NVMe disk"

echo "== gz only: root.img deleted from the EFI partition =="
cp "$D/stick.img" "$D/gzonly.base"
mdel -i "$D/gzonly.base@@$OSB_OFF" ::root.img 2>/dev/null
mcopy -i "$D/gzonly.base@@$OSB_OFF" ::limine.conf "$D/gzonly.conf"
awk '/^\// { keep = ($0 ~ /\(RAM root\)/) } !/^\// && !seen { print } /^\// { seen = 1 } keep' "$D/gzonly.conf" > "$D/gzonly.ram.conf"
mv "$D/gzonly.ram.conf" "$D/gzonly.conf"
mcopy -i "$D/gzonly.base@@$OSB_OFF" -o "$D/gzonly.conf" ::limine.conf
osb_boot "$D" gzonly "$D/gzonly.base" q35 ehci 120 "$LOGIN"
grep -aq "osum: from module" "$D/gzonly.txt" && ok "gz only: root unpacked from root.img.gz and mounted as module" || bad "gz only: root not taken from the module"
grep -aq "$LOGIN" "$D/gzonly.txt" && ok "gz only: login screen reached" || bad "gz only: login screen not reached"
rm -f "$D/gzonly.base"

echo "== counter-proof: xHCI stick without the usb word has no root =="
sed '0,/^cmdline .*/s/ usb / /' "$D/osboot.cfg" > "$D/nousb.cfg"
osb_with_cfg "$D" nousb "$D/nousb.cfg"
OSB_TAIL=3 osb_boot "$D" nousb "$D/nousb.base" q35 xhci 60 "no device carries a root"
rm -f "$D/nousb.base"
grep -aq "no device carries a root" "$D/nousb.txt" && ok "no usb word: no root found" || bad "no usb word: root found anyway"
grep -aq "$LOGIN" "$D/nousb.txt" && bad "no usb word: login reached" || ok "no usb word: no login"

python3 tools/bootloader/mkcfg.py "$D/limine.conf" "$D/single.cfg" --timeout 0 --entries 1 > /dev/null
sed '2a bogus value' "$D/single.cfg" > "$D/broken.cfg"
error_case cbroken "$D/broken.cfg" "config is broken, line 3" "broken config"
sed 's#^kernel .*#kernel /missing.mb#' "$D/single.cfg" > "$D/nokern.cfg"
error_case cnokern "$D/nokern.cfg" "kernel not found: /missing.mb" "missing kernel"

echo "== counter-proof: no osboot.cfg and no limine.conf =="
cp "$D/stick.img" "$D/cnocfg.base"
mdel -i "$D/cnocfg.base@@$OSB_OFF" ::osboot.cfg
osb_without_limine "$D" cnocfg
OSB_TAIL=8 osb_boot "$D" cnocfg "$D/cnocfg.base" q35 ehci 40 "cannot read /limine.conf"
rm -f "$D/cnocfg.base"
grep -aq "cannot read /osboot.cfg at open NOT_FOUND" "$D/cnocfg.txt" && ok "no config: names osboot.cfg and the EFI status" || bad "no config: osboot.cfg message missing"
grep -aq "cannot read /limine.conf at open NOT_FOUND" "$D/cnocfg.txt" && ok "no config: names limine.conf and the EFI status" || bad "no config: limine.conf message missing"
grep -aq "returning to firmware" "$D/cnocfg.txt" && ok "no config: returns to firmware" || bad "no config: no return to firmware"

echo "== osboot.cfg missing: entries come from limine.conf =="
osb_with_cfg "$D" nocfg -
osb_boot "$D" nocfg "$D/nocfg.base" q35 ehci 90 "$LOGIN"
rm -f "$D/nocfg.base"
grep -aq "osboot: start " "$D/nocfg.txt" && ok "limine.conf fallback: osboot started the kernel" || bad "limine.conf fallback: kernel not started"
grep -aq "$LOGIN" "$D/nocfg.txt" && ok "limine.conf fallback: login screen reached" || bad "limine.conf fallback: login screen not reached"

echo "== failed default entry: menu with countdown, next entry boots =="
python3 tools/bootloader/mkcfg.py "$D/limine.conf" "$D/two.cfg" --timeout 0 --entries 2 --logo /osboot.logo > /dev/null
sed '0,/^kernel .*/s##kernel /missing.mb#' "$D/two.cfg" > "$D/fb.cfg"
osb_with_cfg "$D" fb "$D/fb.cfg"
osb_boot "$D" fb "$D/fb.base" q35 ehci 120 "$LOGIN"
rm -f "$D/fb.base"
grep -aq "kernel not found: /missing.mb" "$D/fb.txt" && ok "fallback: error reported" || bad "fallback: error missing"
grep -aq "Boot entries" "$D/fb.txt" && ok "fallback: menu shown after the failure" || bad "fallback: no menu"
grep -aq "$LOGIN" "$D/fb.txt" && ok "fallback: second entry reached login" || bad "fallback: login not reached"

splash_case() {
    local name=$1 res=$2 label=$3
    echo "== splash $label: logo pixels, sharpness, spinner, no menu =="
    python3 tools/bootloader/mkcfg.py "$D/limine.conf" "$D/$name.cfg" --timeout 0 --keywait 12000 --logo /osboot.logo --anim spinner ${res:+--resolution $res} > /dev/null
    osb_with_cfg "$D" "$name" "$D/$name.cfg"
    osb_start "$D" "$name" "$D/$name.base" q35 ehci
    if osb_wait_text "$D" "$name" "osboot" 60; then
        sleep 4
        osb_shot "$D" "$name" "${name}A"
        sleep 1
        osb_shot "$D" "$name" "${name}B"
        [ -z "$res" ] || { grep -aq "osboot: gop $res," "$D/$name.txt" && ok "splash $label: GOP mode $res selected" || bad "splash $label: GOP mode $res not selected"; }
        python3 -I tools/bootloader/shotcheck.py logo "$D/${name}A.ppm" "$D/osboot.logo" && ok "splash $label: logo centered, scaled to the screen height" || bad "splash $label: logo pixels do not match"
        python3 -I tools/bootloader/shotcheck.py sharp "$D/${name}A.ppm" "$D/osboot.logo" && ok "splash $label: logo edges antialiased (blocky counter-proof rejected)" || bad "splash $label: logo edges not sharp"
        python3 -I tools/bootloader/shotcheck.py spinner "$D/${name}A.ppm" "$D/osboot.logo" "$D/${name}B.ppm" && ok "splash $label: spinner drawn and animated" || bad "splash $label: spinner missing or frozen"
        grep -aq "Boot entries" "$D/$name.txt" && bad "splash $label: menu visible without key" || ok "splash $label: no menu without key"
    else
        bad "splash $label: osboot did not start"
    fi
    osb_stop "$D" "$name"
}

splash_case hold "" "default mode"
splash_case holdhi 1920x1080 "1920x1080"
splash_case holdlo 1024x768 "1024x768"

echo "== splash: spinner keeps moving while the kernel is read (throttled disk) =="
python3 tools/bootloader/mkcfg.py "$D/limine.conf" "$D/live.cfg" --timeout 0 --logo /osboot.logo --anim spinner > /dev/null
osb_with_cfg "$D" live "$D/live.cfg"
OSB_DRIVE_OPTS=",throttling.bps-read=3000000" osb_start "$D" live "$D/live.base" q35 ehci
if osb_wait_text "$D" live "osboot" 60; then
    sleep 1
    osb_shot "$D" live l1
    osb_shot "$D" live l2
    osb_shot "$D" live l3
    grep -aq "osboot: read" "$D/live.txt" && bad "live spinner: kernel read finished before the shots" || ok "live spinner: shots taken while the kernel was being read"
    python3 -I tools/bootloader/shotcheck.py live "$D/l1.ppm,$D/l2.ppm,$D/l3.ppm" "$D/osboot.logo" && ok "live spinner: moved between all shots during the read" || bad "live spinner: frozen during the read"
    python3 -I tools/bootloader/shotcheck.py live "$D/l1.ppm,$D/l1.ppm,$D/l1.ppm" "$D/osboot.logo" && bad "live spinner: identical shots accepted as moving" || ok "live spinner: counter-proof, identical shots rejected"
    osb_wait_text "$D" live "osboot: frames" 90
    frames=$(grep -a "osboot: frames" "$D/live.txt" | tail -1 | sed 's/.*frames //' | tr -dc '0-9')
    total=$(grep -a "osboot: read" "$D/live.txt" | tail -1 | sed 's/.*total //' | tr -dc '0-9')
    [ -n "$frames" ] && [ -n "$total" ] && [ "$frames" -ge $((total / 160)) ] && ok "live spinner: $frames frames in $total ms of loading" || bad "live spinner: too few frames (${frames:-?} in ${total:-?} ms)"
else
    bad "live spinner: osboot did not start"
fi
osb_stop "$D" live

echo "== Esc opens the menu, Enter boots =="
osb_start "$D" esc "$D/hold.base" q35 ehci
if osb_wait_text "$D" esc "osboot" 60; then
    sleep 4
    osb_hmp "$D" esc "sendkey esc" 0.5
    osb_wait_text "$D" esc "Boot entries" 20 && ok "Esc: menu shown" || bad "Esc: no menu"
    sleep 1
    osb_shot "$D" esc shotM
    python3 -I tools/bootloader/shotcheck.py nologo "$D/shotM.ppm" "$D/osboot.logo" && ok "Esc: logo replaced by the menu" || bad "Esc: logo still on screen"
    osb_hmp "$D" esc "sendkey ret" 0.5
    osb_wait_text "$D" esc "$LOGIN" 90 && ok "Esc: Enter boots to login" || bad "Esc: login not reached after Enter"
else
    bad "Esc: osboot did not start"
fi
osb_stop "$D" esc

echo "== default beyond entry count falls back to entry 1 =="
sed 's/^default .*/default 9/' "$D/osboot.cfg" > "$D/fall.cfg"
osb_with_cfg "$D" fall "$D/fall.cfg"
osb_boot "$D" fall "$D/fall.base" q35 ehci 60 "^smp: cpus"
rm -f "$D/fall.base"
first=$(grep -m1 '^entry ' "$D/osboot.cfg" | cut -d' ' -f2-)
grep -aq "osboot: start $first" "$D/fall.txt" && ok "default 9: started entry 1 ($first)" || bad "default 9: entry 1 not started"
grep -aq "^smp: cpus" "$D/fall.txt" && ok "default 9: kernel runs" || bad "default 9: kernel did not run"

echo "== control: Limine stick unchanged =="
osb_boot "$D" lim "$D/limine.img" q35 ehci 90 "$LOGIN"
grep -aq "$LOGIN" "$D/lim.txt" && ok "Limine: login screen reached (${OSB_MS} ms)" || bad "Limine: login screen not reached"
grep -aq "osboot" "$D/lim.txt" && bad "Limine control printed osboot lines" || ok "Limine control: no osboot line"

echo "OSBOOT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
