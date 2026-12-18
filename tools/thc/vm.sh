#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# QEMU part of the thc gate. Sourced by run.sh (needs ok/bad counters and $D).
# QEMU has no THC, so the same signed module binds the QEMU "edu" device (1234:11e8) in its sim mode:
# it pre-fills the RX ring with a descriptor answer and IPTS pen reports and the poll hook feeds them
# through the real k_input_touch path into the kernel input stack.

has() { grep -qaF -- "$2" "$1" && ok "$3" || bad "$3 -- '$2' missing"; }
hasnot() { grep -qaF -- "$2" "$1" && bad "$3 -- '$2' is there" || ok "$3"; }

vm_image() { # name files...
    local name=$1; shift
    bash tools/mkfsfi/mkfs.sh build "$D/d-$name.img" 20000 /lib/ /lib/drivers/ \
        "/lib/mono.ttf=assets/osum-mono.ttf" "/lib/sans.ttf=assets/osum-sans.ttf" \
        /bin/ /t/ /tmp/ /proc/ /dev/ /system/ /etc/ /var/ \
        $(for p in $VM_PROGS; do echo "/bin/$p=$D/bin/$p.elf"; done) "/t/s.sh=$D/s.sh" "$@"
}

vm_run() { # name
    local name=$1
    timeout 150 qemu-system-x86_64 -accel "$OSUM_QEMU_ACCEL" -smp 1 -kernel "$D/k0.img" -m 512 \
        -append "osum vfs script=sh /t/s.sh;exit" \
        -serial "file:$D/o-$name.txt" -display none -no-reboot \
        -drive "file=$D/d-$name.img,format=raw,if=ide,index=0" \
        -device isa-debug-exit,iobase=0xf4,iosize=0x04 -vga none -device bochs-display -device edu > /dev/null 2>&1
    tr -cd '\11\12\15\40-\176' < "$D/o-$name.txt" > "$D/$name.klar"
}

vm_package() { # outdir name rights match...
    local out=$1 name=$2 rights=$3; shift 3
    local m=(); for x in "$@"; do m+=(--match "$x"); done
    python3 tools/drvstore/mkpkg.py build "$out" --module "$D/intelthc.omod" --name "$name" --rights "$rights" "${m[@]}" > /dev/null
}

vm_files() { # pkgdir name -> image file list
    local f; for f in $(ls "$1/$2"); do echo "/lib/drivers/$2/$f=$1/$2/$f"; done
}

vm_part() {
    . tools/lib/qemu.sh
    osum_accel_waehlen thc
    VM_PROGS="sh cat echo sleep drvctl touchdemo"
    bash tools/thc/build.sh "$D/real" > "$D/build.txt" 2>&1 && ok "intelthc package builds, validates and bundles" || { bad "package build"; tail -5 "$D/build.txt"; return; }
    cp "$D/real/intelthc/intelthc.omod" "$D/intelthc.omod"
    mkdir -p "$D/bin" "$D/pk-in" "$D/pk-no"
    bash tools/sync/build.sh "$D/bin" 0 $VM_PROGS > "$D/progs.txt" 2>&1 && ok "guest programs build" || { bad "programs"; head -5 "$D/progs.txt"; return; }
    if [ -n "${THC_KERNEL:-}" ]; then cp "$THC_KERNEL" "$D/k0.img"; ok "kernel supplied"; else
        ./tools/build-kernel.sh "$D/k0.img" --stufe 0 > "$D/k.txt" 2>&1 && ok "kernel builds" || { bad "kernel"; tail -5 "$D/k.txt"; return; }; fi
    cat > "$D/s.sh" <<'EOS'
echo ==RUN==
cat /proc/drivers
drvctl list
echo ==MATCH==
drvctl match pci 8086:a0d0:1414:0053
drvctl match pci 8086:a0d0
drvctl match pci 8086:a0d1
drvctl match pci 8086:9a49
echo ==INPUT==
sleep 1
cat /proc/inputdiag
echo ==TOUCHEV==
touchdemo
# The sim polls once per kernel tick: 250 silent polls (idle mode) need about 2.5 s.
sleep 4
echo ==UNLOAD==
drvctl unload thcsim
echo ==END==
EOS
    vm_package "$D/pk-in" thcsim pci-cfg,mmio,dma,input "pci 1234:11e8"
    vm_package "$D/pk-no" thcsim pci-cfg,mmio,dma "pci 1234:11e8"
    local real; real=$(vm_files "$D/real" intelthc)
    vm_image in /lib/drivers/intelthc/ /lib/drivers/thcsim/ $real $(vm_files "$D/pk-in" thcsim)
    vm_run in
    vm_image no /lib/drivers/thcsim/ $(vm_files "$D/pk-no" thcsim)
    vm_run no
    vm_check
}

vm_check() {
    local f="$D/in.klar" n="$D/no.klar"
    has "$f" "==END==" "input right: script ran to the end"
    hasnot "$f" "EXCEPTION" "input right: no kernel exception"
    has "$f" "drvstore: bind thcsim -> " "input right: store bound the module to the device"
    has "$f" "intelthc: touch id=7 mode=5" "descriptor answer scanned: touch report 7, mode report 5"
    has "$f" "intelthc: dispatched frames=11 rc=0 events=3 fingers=11" "11 RX frames drained, none rejected, 3 pen events and 11 finger records decoded"
    has "$f" "intelthc: bounds s=3 x=3 z=3" "k_input_touch rejects bad slot, coordinate and range"
    has "$f" "intelthc: ready" "module initialised and registered the poll hook"
    has "$f" "intelthc: poll idle ms=40" "silent controller: the poll hook moved to the idle rate (second tag registered, first dropped)"
    has "$f" "drv=thcsim src=store bind=bound" "/proc/drivers lists the package as bound"
    has "$f" "hid keys=0 moves=10 wheels=0 touches=6 reports=10 drops=0" "pen and finger frames reached the input stack (hidin: 3 pen + 7 finger reports)"
    has "$f" "touchdemo: ev t=1 slot=0 dev=1" "finger 1 of the heatmap sequence arrives as DOWN in slot 0 of /proc/touchev"
    has "$f" "touchdemo: ev t=1 slot=1 dev=1" "finger 2 gets its own slot 1"
    has "$f" "intelthc: multi n=2 c0=" "a two-contact heatmap frame is logged with the geometry of its contacts"
    hasnot "$f" "touchdemo: ev t=1 slot=2 dev=1" "no phantom third contact (flicker grace and slot reuse rules hold)"
    has "$f" "touchdemo: ev t=3 slot=0 dev=1" "finger 1 lifts: UP in slot 0"
    has "$f" "touchdemo: ev t=3 slot=1 dev=1" "finger 2 lifts: UP in slot 1"
    has "$f" "touchdemo: ev t=4 slot=255 dev=1" "finger moves became touch screen gestures (pointer emulation input)"
    has "$f" "touchdemo: ev t=1 slot=0 dev=3" "the pen sample still arrives as a pen DOWN"
    has "$f" "intelthc: exit unreg=0" "unload unregisters the poll hook"
    has "$f" "pkg intelthc version=1 rank=10 sig=ok" "drvctl list shows the real package with a valid signature"
    local m; m=$(sed -n '/==MATCH==/,/==INPUT==/p' "$f")
    [ "$(printf '%s\n' "$m" | grep -ac 'intelthc')" = 3 ] && ok "drvctl match: a0d0 (with subsystem 1414:0053), a0d0, a0d1 resolve to intelthc" || bad "drvctl match lines: $m"
    has "$n" "intelthc: poll_reg=1 touch_rc=1" "without the input right poll_reg and k_input_touch are denied"
    has "$n" "hid keys=0 moves=0 wheels=0 touches=0 reports=0 drops=0" "without the input right no event reaches the input stack"
    hasnot "$n" "intelthc: poll idle" "without the input right no poll rate change is attempted"
    hasnot "$n" "intelthc: ready" "without the input right the module does not claim to be ready"
    has "$n" "touchdemo: events=0" "without the input right /proc/touchev stays empty"
    hasnot "$n" "intelthc: multi n=" "without the input right no multi-finger line is logged"
}
