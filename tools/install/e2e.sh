#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/install/e2e.sh -- End-to-end installer gate (UEFI/OVMF):
#   0. Default ota.conf channel=dev check + Secure Boot status probe
#   1. Install from USB stick onto empty virtual NVMe (OVMF, Secure Boot off)
#   2. Reboot WITHOUT stick -> glogin -> sign in -> taskbar
#   3. Local signed HTTPS feed update on installed NVMe (bad-sig counter-proof + good update -> slot B trial -> confirm)
#   4. Dual-boot onto Windows-like GPT disk (preserves Windows partitions + EFI files) + UEFI NVRAM bootreg entry
#
# Run under heavy:
#   /root/jarvis/bin/heavy bash tools/install/e2e.sh
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/brand-env.sh
. tools/lib/qemu.sh
export FIRNLIB="$(pwd)/lib"

HELPER=tools/install/e2e_helper.py
OVMF_CODE=/usr/share/OVMF/OVMF_CODE_4M.fd
OVMF_VARS=/usr/share/OVMF/OVMF_VARS_4M.fd
OVMF_SB_CODE=/usr/share/OVMF/OVMF_CODE_4M.secboot.fd
OVMF_SB_VARS=/usr/share/OVMF/OVMF_VARS_4M.ms.fd
PORT=${E2E_PORT:-$((18600 + ($$ % 400)))}
PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); printf '  OK    %s\n' "$1"; }
bad() { FAIL=$((FAIL + 1)); printf '  FAIL  %s\n' "$1"; }

for tool in qemu-system-x86_64 sgdisk mcopy mdir mkfs.vfat python3; do
    command -v "$tool" > /dev/null 2>&1 || { echo "INSTALLE2E: skipped, $tool missing"; exit 0; }
done
[ -r "$OVMF_CODE" ] && [ -r "$OVMF_VARS" ] || { echo "INSTALLE2E: skipped, OVMF missing"; exit 0; }

T=$(mktemp -d)
SRVPID=""
QPID=""
stop_srv() { [ -n "$SRVPID" ] && { kill "$SRVPID" 2>/dev/null; wait "$SRVPID" 2>/dev/null; }; SRVPID=""; }
stop_q()   { [ -n "$QPID" ]   && { kill "$QPID"   2>/dev/null; wait "$QPID"   2>/dev/null; }; QPID=""; }
cleanup()  { stop_q; stop_srv; [ -n "${E2E_KEEP:-}" ] || rm -rf "$T"; }
trap cleanup EXIT

KVM=(); [ -w /dev/kvm ] && KVM=(-accel kvm -cpu host)
OFF=$((2048 * 512))

start_srv() {
    local root=$1
    stop_srv
    : > "$T/srv.log"
    python3 tools/ota/server.py --wurzel "$root" --port "$PORT" \
        --cert "$T/certs/srv.pem" --key "$T/certs/srv.key" \
        --log "$T/srv.log" > "$T/srv.out" 2>&1 &
    SRVPID=$!
    local i
    for i in $(seq 1 40); do
        grep -qa "^START port=$PORT " "$T/srv.log" 2>/dev/null && return 0
        sleep 0.2
    done
    return 1
}

wait_log() { # file pattern seconds pid
    local t=0
    while [ "$t" -lt "$3" ]; do
        grep -aqE -- "$2" "$1" 2>/dev/null && return 0
        kill -0 "$4" 2>/dev/null || return 1
        sleep 1; t=$((t + 1))
    done
    return 1
}

clean_log() { tr -d '\r' < "$1" | sed 's/\x1b\[[0-9;=?]*[A-Za-z]//g'; }

echo "== 0. default channel check & local signing fixtures =="
if awk '/EOFOTA/{p=0} p; /ota\.conf" <<EOFOTA/{p=1}' tools/usbimg/build.sh | grep -qx 'channel=dev'; then
    ok "tools/usbimg/build.sh writes channel=dev by default"
else
    bad "tools/usbimg/build.sh default ota.conf missing channel=dev"
fi
if grep -q 'HP_STICK.*channel=dev' tools/usbimg/build.sh; then
    bad "tools/usbimg/build.sh still has HP_STICK-only channel=dev special case"
else
    ok "no HP_STICK-only channel=dev special case remains"
fi

# Generate test signing keypair + local HTTPS certificate for 10.0.2.2
OPK=$(python3 tools/lib/opkpfad.py)
python3 "$OPK" schluessel "$T" > "$T/key.log" 2>&1 \
    && cp "$T/oeffentlich.key" "$T/schluessel.pub" \
    && ok "test Ed25519 signing keypair generated" \
    || { cat "$T/key.log"; bad "signing keypair failed"; exit 1; }
python3 tools/ota/mkcerts.py "$T/certs" ota.test 10.0.2.2 > "$T/certs.log" 2>&1 \
    && ok "local HTTPS certificate for 10.0.2.2 generated" \
    || { cat "$T/certs.log"; bad "mkcerts.py failed"; exit 1; }

cat > "$T/ota.conf" <<EOF
source=https://10.0.2.2:$PORT
name=ota.test
channel=dev
interval=3600
auto=false
timeout=30
EOF

if [ -n "${STICK_BAU:-}" ] && ls "$STICK_BAU"/*usb*.img > /dev/null 2>&1; then
    BAU=$STICK_BAU
    ok "reusing prebuilt stick from STICK_BAU=$BAU"
else
    BAU=$T/bau
    echo "== building stick image (BOOT_KERNEL_COPY=1, SYS_BUILD=100, local OTA trust) =="
    BOOT_KERNEL_COPY=1 IMAGE_PROFILE=test SYS_BUILD=100 \
        OTA_CONF="$T/ota.conf" OTA_ROOTS="$T/certs/ca.pem" OTA_KEY="$T/schluessel.pub" \
        bash tools/usbimg/build.sh "$BAU" > "$T/bau.log" 2>&1 \
        && ok "stick image built" \
        || { tail -20 "$T/bau.log"; bad "tools/usbimg/build.sh failed"; exit 1; }
fi
STICK_ORIG=$(ls "$BAU"/*usb*.img | head -1)
cp "$STICK_ORIG" "$T/stick-empty.img"
cp "$STICK_ORIG" "$T/stick-dual.img"

# Secure Boot status check: osboot BOOTX64.EFI is currently unsigned PE/COFF.
if [ -r "$OVMF_SB_CODE" ] && [ -r "$OVMF_SB_VARS" ]; then
    cp "$OVMF_SB_VARS" "$T/vars-sb.fd"
    : > "$T/sb.txt"
    timeout 10 qemu-system-x86_64 "${KVM[@]}" -machine q35,smm=on -smp 2 -m 512 \
        -global driver=cfi.pflash01,property=secure,value=on \
        -drive "if=pflash,format=raw,readonly=on,file=$OVMF_SB_CODE" \
        -drive "if=pflash,format=raw,file=$T/vars-sb.fd" \
        -serial "file:$T/sb.txt" -display none -no-reboot -nic none \
        -device qemu-xhci,id=xh1 \
        -drive "if=none,id=stick,file=$STICK_ORIG,format=raw" \
        -device usb-storage,bus=xh1.0,drive=stick,bootindex=0 > /dev/null 2>&1 || true
    if grep -aq 'osboot:' "$T/sb.txt"; then
        ok "secure-boot probe: osboot booted with Secure Boot ON"
    else
        ok "secure-boot probe: Secure Boot ON blocks unsigned osboot (documented: requires Secure Boot OFF)"
    fi
fi

# Extract base kernel + bootreg from the stick for feed update & dual-boot NVRAM registration
mcopy -i "$STICK_ORIG@@$OFF" ::/osum.mb "$T/base-osum.mb" || { bad "cannot read osum.mb from stick"; exit 1; }
mcopy -i "$STICK_ORIG@@$OFF" ::/EFI/BOOT/bootreg.efi "$T/bootreg.efi" || { bad "cannot read bootreg.efi from stick"; exit 1; }
mcopy -i "$STICK_ORIG@@$OFF" ::/EFI/BOOT/bootreg.cfg "$T/bootreg.cfg" || { bad "cannot read bootreg.cfg from stick"; exit 1; }

echo "== 1. empty NVMe install from USB stick under OVMF =="
mcopy -i "$T/stick-empty.img@@$OFF" ::/osboot.cfg "$T/stick-empty.cfg0"
python3 -I "$HELPER" first-cmdline "$T/stick-empty.cfg0" "$T/stick-empty.cfg" \
    "osum vfs fastboot gfx wm wig wmhold wmdauer wighalt=3500 usb hidgen nosched noproc nofs lang=en wigapp=/bin/installer,now,account=e2e,password=e2epass123"
mcopy -o -i "$T/stick-empty.img@@$OFF" "$T/stick-empty.cfg" ::/osboot.cfg

dd if=/dev/zero of="$T/nvme.img" bs=1M count=0 seek=2048 status=none
cp "$OVMF_VARS" "$T/vars1.fd"
: > "$T/inst1.txt"
timeout 900 qemu-system-x86_64 "${KVM[@]}" -machine q35 -smp 2 -m 2048 \
    -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" \
    -drive "if=pflash,format=raw,file=$T/vars1.fd" \
    -serial "file:$T/inst1.txt" -display none -no-reboot -nic none -vga std \
    -device qemu-xhci,id=xh1 \
    -drive "if=none,id=stick,file=$T/stick-empty.img,format=raw" \
    -device usb-storage,bus=xh1.0,drive=stick,bootindex=0 \
    -drive "if=none,id=nv,file=$T/nvme.img,format=raw" \
    -device nvme,drive=nv,serial=e2e1 \
    -monitor "unix:$T/mon1.sock,server,nowait" > "$T/q1.log" 2>&1 &
QPID=$!
wait_log "$T/inst1.txt" "installer: done 0|installer: fail" 600 "$QPID"
python3 -I "$HELPER" quit "$T/mon1.sock"; sleep 1; stop_q

grep -aq "installer: done 0" "$T/inst1.txt" \
    && ok "empty NVMe: installer finished (done 0)" \
    || { tail -20 "$T/inst1.txt"; bad "empty NVMe: installer did not finish cleanly"; }
sgdisk -p "$T/nvme.img" | grep -q "EF00" \
    && ok "empty NVMe: GPT has EFI System Partition" \
    || bad "empty NVMe: GPT missing EF00"
mdir -i "$T/nvme.img@@$OFF" ::/EFI/BOOT/BOOTX64.EFI > /dev/null 2>&1 \
    && mdir -i "$T/nvme.img@@$OFF" ::/osum.mb > /dev/null 2>&1 \
    && mdir -i "$T/nvme.img@@$OFF" ::/osboot.cfg > /dev/null 2>&1 \
    && ok "empty NVMe: ESP has BOOTX64.EFI, osum.mb, osboot.cfg" \
    || bad "empty NVMe: ESP missing boot files"

echo "== 2. reboot WITHOUT stick -> glogin -> sign in -> taskbar =="
cp "$OVMF_VARS" "$T/vars2.fd"
: > "$T/boot-gui.txt"
timeout 300 qemu-system-x86_64 "${KVM[@]}" -machine q35 -smp 2 -m 2048 \
    -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" \
    -drive "if=pflash,format=raw,file=$T/vars2.fd" \
    -serial "file:$T/boot-gui.txt" -display none -no-reboot -nic user -vga std \
    -device qemu-xhci,id=xh1 -device usb-kbd,bus=xh1.0 \
    -drive "if=none,id=nv,file=$T/nvme.img,format=raw" \
    -device nvme,drive=nv,serial=e2e1,bootindex=0 \
    -monitor "unix:$T/mon2.sock,server,nowait" > "$T/q2.log" 2>&1 &
QPID=$!
if wait_log "$T/boot-gui.txt" "glogin: first up=" 180 "$QPID"; then
    ok "installed NVMe (no stick): reached glogin"
    sleep 2
    python3 -I "$HELPER" send-keys "$T/mon2.sock" "e2epass123"
    if wait_log "$T/boot-gui.txt" "taskbar:" 90 "$QPID"; then
        ok "installed NVMe: signed in and taskbar started"
    else
        bad "installed NVMe: taskbar did not appear after login"
    fi
else
    bad "installed NVMe: did not reach glogin"
fi
grep -aq "glogin: signed in as e2e" "$T/boot-gui.txt" \
    && ok "installed NVMe: account e2e authenticated" \
    || bad "installed NVMe: account e2e did not authenticate"
python3 -I "$HELPER" quit "$T/mon2.sock"; sleep 1; stop_q

echo "== 3. local signed HTTPS feed update on installed NVMe =="
OLD_COMMIT=$(grep -aoE 'osum [0-9a-f]{7}' "$T/boot-gui.txt" | head -1 | awk '{print $2}')
NEW_COMMIT=$(printf '%s-e2e' "${OLD_COMMIT:-abcdef0}" | sha256sum | cut -c1-7)
mkdir -p "$T/img-new" "$T/ovl"
python3 -I "$HELPER" patch-kernel "$T/base-osum.mb" "$T/img-new/osum.mb" "$NEW_COMMIT"
printf 'INSTALLE2E-FEED-OVERLAY-200\n' > "$T/ovl/e2e-upd.txt"
printf 'E2E gate update build 200 (%s)\n' "$NEW_COMMIT" > "$T/notes.txt"

python3 tools/ota/publish_system.py "$T/img-new" "$T/feed-good" dev --key "$T/geheim.key" \
    --count 200 --notes "$T/notes.txt" --overlay "$T/ovl" --gz > "$T/pub-good.log" 2>&1 \
    && ok "signed build-200 feed published (commit $NEW_COMMIT)" \
    || { cat "$T/pub-good.log"; bad "publish_system good failed"; }
python3 tools/ota/publish_system.py "$T/img-new" "$T/feed-badsig" dev --key "$T/geheim.key" \
    --count 200 --bad-sig > "$T/pub-bad.log" 2>&1 \
    && ok "bad-signature counter-proof feed published" \
    || { cat "$T/pub-bad.log"; bad "publish_system bad-sig failed"; }

run_nvme_script() { # tag script mode(first|keep)
    local tag=$1 sc=$2 mode=$3
    mcopy -i "$T/nvme.img@@$OFF" ::/osboot.cfg "$T/$tag.cfg0"
    if [ "$mode" = first ]; then
        python3 -I "$HELPER" first-cmdline "$T/$tag.cfg0" "$T/$tag.cfg" \
            "osum vfs nokbd nosched noproc nofs noring3 nic nip=10.0.2.15/24 ngw=10.0.2.2 nsvc=0 nwait=0 initsh script=$sc"
    else
        python3 -I "$HELPER" swap-script "$T/$tag.cfg0" "$T/$tag.cfg" "$sc"
    fi
    mcopy -o -i "$T/nvme.img@@$OFF" "$T/$tag.cfg" ::/osboot.cfg
    cp "$OVMF_VARS" "$T/vars-$tag.fd"
    : > "$T/$tag.txt"
    timeout 240 qemu-system-x86_64 "${KVM[@]}" -machine q35 -smp 2 -m 2048 \
        -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" \
        -drive "if=pflash,format=raw,file=$T/vars-$tag.fd" \
        -serial "file:$T/$tag.txt" -display none -no-reboot -nic user -vga std \
        -drive "if=none,id=nv,file=$T/nvme.img,format=raw" \
        -device nvme,drive=nv,serial=e2e1,bootindex=0 -device isa-debug-exit,iobase=0xf4,iosize=0x04 > "$T/q-$tag.log" 2>&1 || true
    clean_log "$T/$tag.txt" > "$T/$tag.clean"
}

# 3a. Counter-proof: bad signature must be rejected
start_srv "$T/feed-badsig" || { bad "HTTPS server failed (bad-sig)"; exit 1; }
run_nvme_script upd-bad "cat /system/SYSVERSION;ota system search;ota system apply;exit" first
if grep -q "SIGNATURE" "$T/upd-bad.clean" && ! grep -q "system: staged in slot B" "$T/upd-bad.clean"; then
    ok "counter-proof: bad-signature feed refused (SIGNATURE rejected, slot B not staged)"
else
    bad "counter-proof: bad-signature feed not properly rejected"
fi

# 3b. Good signed feed: search -> apply -> reboot into slot B -> confirm
start_srv "$T/feed-good" || { bad "HTTPS server failed (good)"; exit 1; }
run_nvme_script upd-apply "ota system search;ota system apply;ota system status;exit" first
grep -q "system: update available" "$T/upd-apply.clean" \
    && ok "feed update: ota system search found build 200" \
    || bad "feed update: search did not find build 200"
grep -q "system: staged in slot B" "$T/upd-apply.clean" \
    && ok "feed update: ota system apply staged slot B" \
    || { tail -25 "$T/upd-apply.clean"; bad "feed update: apply did not stage slot B"; }
stop_srv

# 3c. Trial boot of slot B (keeps default 2 written by ota system apply) -> confirm
run_nvme_script upd-trial "cat /bin/e2e-upd.txt;ota system status;ota confirm;cat /system/SYSVERSION;ota system status;exit" keep
grep -q "osum $NEW_COMMIT" "$T/upd-trial.clean" \
    && ok "feed update: trial booted new kernel ($NEW_COMMIT)" \
    || bad "feed update: trial did not boot new kernel $NEW_COMMIT"
grep -q "00000200" "$T/upd-trial.clean" \
    && ok "feed update: /system/SYSVERSION is 00000200" \
    || bad "feed update: SYSVERSION not updated"
grep -q "INSTALLE2E-FEED-OVERLAY-200" "$T/upd-trial.clean" \
    && ok "feed update: overlay file /bin/e2e-upd.txt present" \
    || bad "feed update: overlay file missing"
grep -qE "system: confirmed|system: no update pending" "$T/upd-trial.clean" \
    && ok "feed update: slot B confirmed and promoted" \
    || bad "feed update: confirm did not promote slot B"

echo "== 4. dual-boot onto Windows-like GPT disk + UEFI NVRAM bootreg =="
bash tools/dual/fremdplatte.sh "$T/win.img" 512 > "$T/fremd.log" 2>&1 \
    && ok "Windows-like GPT disk created (512 MiB)" \
    || { cat "$T/fremd.log"; bad "fremdplatte.sh failed"; exit 1; }

# Add a sentinel \EFI\BOOT\BOOTX64.EFI just like a real Windows ESP so we prove
# dual-boot leaves Windows's fallback loader untouched and relies on \EFI\<slug>\ + NVRAM.
mmd -i "$T/win.img@@$OFF" ::/EFI/BOOT > /dev/null 2>&1 || true
printf 'WINDOWS-FALLBACK-SENTINEL-E2E\n' > "$T/win-fb.bin"
mcopy -o -i "$T/win.img@@$OFF" "$T/win-fb.bin" ::/EFI/BOOT/BOOTX64.EFI

WIN_DATA_START=$(sgdisk -i 2 "$T/win.img" | sed -n 's/First sector: \([0-9]*\).*/\1/p')
WIN_DATA_END=$(sgdisk -i 2 "$T/win.img" | sed -n 's/Last sector: \([0-9]*\).*/\1/p')
WIN_DATA_CNT=$((WIN_DATA_END - WIN_DATA_START + 1))
SHA_DATA_PRE=$(dd if="$T/win.img" bs=512 skip="$WIN_DATA_START" count="$WIN_DATA_CNT" status=none | sha256sum | cut -d' ' -f1)
SHA_BM_PRE=$(mcopy -i "$T/win.img@@$OFF" ::/EFI/Microsoft/Boot/bootmgfw.efi - | sha256sum | cut -d' ' -f1)
SHA_BCD_PRE=$(mcopy -i "$T/win.img@@$OFF" ::/EFI/Microsoft/Boot/BCD - | sha256sum | cut -d' ' -f1)
SHA_FB_PRE=$(mcopy -i "$T/win.img@@$OFF" ::/EFI/BOOT/BOOTX64.EFI - | sha256sum | cut -d' ' -f1)

mcopy -i "$T/stick-dual.img@@$OFF" ::/osboot.cfg "$T/stick-dual.cfg0"
python3 -I "$HELPER" first-cmdline "$T/stick-dual.cfg0" "$T/stick-dual.cfg" \
    "osum vfs fastboot gfx wm wig wmhold wmdauer wighalt=3500 usb hidgen nosched noproc nofs lang=en wigapp=/bin/installer,now,beside,account=e2e,password=e2epass123"
mcopy -o -i "$T/stick-dual.img@@$OFF" "$T/stick-dual.cfg" ::/osboot.cfg

cp "$OVMF_VARS" "$T/vars-dual.fd"
: > "$T/inst-dual.txt"
timeout 900 qemu-system-x86_64 "${KVM[@]}" -machine q35 -smp 2 -m 2048 \
    -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" \
    -drive "if=pflash,format=raw,file=$T/vars-dual.fd" \
    -serial "file:$T/inst-dual.txt" -display none -no-reboot -nic none -vga std \
    -device qemu-xhci,id=xh1 \
    -drive "if=none,id=stick,file=$T/stick-dual.img,format=raw" \
    -device usb-storage,bus=xh1.0,drive=stick,bootindex=0 \
    -drive "if=none,id=nv,file=$T/win.img,format=raw" \
    -device nvme,drive=nv,serial=e2e2 \
    -monitor "unix:$T/mond.sock,server,nowait" > "$T/qd.log" 2>&1 &
QPID=$!
wait_log "$T/inst-dual.txt" "installer: done 0|installer: fail" 600 "$QPID"
python3 -I "$HELPER" quit "$T/mond.sock"; sleep 1; stop_q

grep -aq "installer: foreign_esp=1" "$T/inst-dual.txt" \
    && grep -aq "installer: done 0" "$T/inst-dual.txt" \
    && ok "dual-boot: installer detected foreign ESP and finished (done 0)" \
    || { tail -25 "$T/inst-dual.txt"; bad "dual-boot: installer beside failed"; }

SHA_DATA_POST=$(dd if="$T/win.img" bs=512 skip="$WIN_DATA_START" count="$WIN_DATA_CNT" status=none | sha256sum | cut -d' ' -f1)
SHA_BM_POST=$(mcopy -i "$T/win.img@@$OFF" ::/EFI/Microsoft/Boot/bootmgfw.efi - 2>/dev/null | sha256sum | cut -d' ' -f1)
SHA_BCD_POST=$(mcopy -i "$T/win.img@@$OFF" ::/EFI/Microsoft/Boot/BCD - 2>/dev/null | sha256sum | cut -d' ' -f1)
SHA_FB_POST=$(mcopy -i "$T/win.img@@$OFF" ::/EFI/BOOT/BOOTX64.EFI - 2>/dev/null | sha256sum | cut -d' ' -f1)

[ "$SHA_DATA_POST" = "$SHA_DATA_PRE" ] \
    && ok "dual-boot: Windows data partition bit-for-bit intact" \
    || bad "dual-boot: Windows data partition was modified!"
[ "$SHA_BM_POST" = "$SHA_BM_PRE" ] && [ "$SHA_BCD_POST" = "$SHA_BCD_PRE" ] \
    && ok "dual-boot: Windows bootmgfw.efi and BCD intact" \
    || bad "dual-boot: Windows EFI files were modified!"
[ "$SHA_FB_POST" = "$SHA_FB_PRE" ] \
    && ok "dual-boot: existing EFI/BOOT/BOOTX64.EFI untouched" \
    || bad "dual-boot: existing EFI/BOOT/BOOTX64.EFI was overwritten!"
sgdisk -i 3 "$T/win.img" > /dev/null 2>&1 \
    && ok "dual-boot: partition 3 created for $BRAND_PRODUCT" \
    || bad "dual-boot: partition 3 missing"
mdir -i "$T/win.img@@$OFF" "::/EFI/$BRAND_SLUG/BOOTX64.EFI" > /dev/null 2>&1 \
    && mdir -i "$T/win.img@@$OFF" "::/EFI/$BRAND_SLUG/osum.mb" > /dev/null 2>&1 \
    && ok "dual-boot: ESP has EFI/$BRAND_SLUG/BOOTX64.EFI and osum.mb" \
    || bad "dual-boot: ESP missing EFI/$BRAND_SLUG/ loader/kernel"

# Build minimal bootreg stick image from the stick's own bootreg.efi + bootreg.cfg
dd if=/dev/zero of="$T/regstick.img" bs=1M count=0 seek=16 status=none
mkfs.vfat -F 16 "$T/regstick.img" > /dev/null 2>&1
mmd -i "$T/regstick.img" ::/EFI ::/EFI/BOOT
mcopy -i "$T/regstick.img" "$T/bootreg.efi" ::/EFI/BOOT/BOOTX64.EFI
mcopy -i "$T/regstick.img" "$T/bootreg.cfg" ::/EFI/BOOT/bootreg.cfg

# Counter-proof: fresh NVRAM + dual-boot disk alone does NOT boot OrientOS (Windows fallback intact)
cp "$OVMF_VARS" "$T/vars-nvram.fd"
: > "$T/dual-pre.txt"
timeout 25 qemu-system-x86_64 "${KVM[@]}" -machine q35 -smp 2 -m 1024 \
    -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" \
    -drive "if=pflash,format=raw,file=$T/vars-nvram.fd" \
    -drive "if=none,id=nv,file=$T/win.img,format=raw" \
    -device nvme,drive=nv,serial=e2e2,bootindex=0 \
    -serial "file:$T/dual-pre.txt" -display none -no-reboot -nic none > /dev/null 2>&1 || true
if grep -aq "osum: mount=" "$T/dual-pre.txt"; then
    bad "dual-boot counter-proof: fresh NVRAM unexpectedly booted OrientOS without bootreg"
else
    ok "dual-boot counter-proof: fresh NVRAM does not hijack Windows fallback"
fi

# Register UEFI NVRAM entry with the stick's bootreg.efi
: > "$T/dual-reg.txt"
timeout 90 qemu-system-x86_64 "${KVM[@]}" -machine q35 -smp 2 -m 1024 \
    -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" \
    -drive "if=pflash,format=raw,file=$T/vars-nvram.fd" \
    -drive "if=none,id=nv,file=$T/win.img,format=raw" \
    -device nvme,drive=nv,serial=e2e2,bootindex=1 \
    -drive "if=none,id=reg,file=$T/regstick.img,format=raw" \
    -device virtio-blk-pci,drive=reg,bootindex=0 \
    -serial "file:$T/dual-reg.txt" -display none -no-reboot -nic none > /dev/null 2>&1 &
QPID=$!
wait_log "$T/dual-reg.txt" "bootreg: (registered|already|NOT FOUND|FAILED)" 70 "$QPID"
sleep 2; stop_q
clean_log "$T/dual-reg.txt" > "$T/dual-reg.clean"
grep -qE "bootreg: registered Boot[0-9A-F]{4} $BRAND_PRODUCT -> .*\\\\EFI\\\\$BRAND_SLUG\\\\BOOTX64.EFI verified" "$T/dual-reg.clean" \
    && ok "dual-boot: UEFI NVRAM entry registered and verified" \
    || { grep "bootreg:" "$T/dual-reg.clean" | head -5; bad "dual-boot: bootreg did not register NVRAM entry"; }

# Remove stick, boot dual-boot NVMe using the registered UEFI NVRAM entry
: > "$T/dual-boot.txt"
timeout 120 qemu-system-x86_64 "${KVM[@]}" -machine q35 -smp 2 -m 2048 \
    -drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" \
    -drive "if=pflash,format=raw,file=$T/vars-nvram.fd" \
    -drive "if=none,id=nv,file=$T/win.img,format=raw" \
    -device nvme,drive=nv,serial=e2e2 \
    -serial "file:$T/dual-boot.txt" -display none -no-reboot -nic none -vga std > /dev/null 2>&1 &
QPID=$!
wait_log "$T/dual-boot.txt" "osum: mount=1" 90 "$QPID"
stop_q
grep -aq "osum: mount=1" "$T/dual-boot.txt" \
    && ok "dual-boot: stick removed, firmware booted $BRAND_PRODUCT via NVRAM entry (mount=1)" \
    || { tail -15 "$T/dual-boot.txt"; bad "dual-boot: firmware did not boot $BRAND_PRODUCT from NVRAM"; }

echo "INSTALLE2E: $PASS ok, $FAIL fail"
[ "$FAIL" = 0 ]
