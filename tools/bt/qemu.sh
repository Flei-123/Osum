#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
HERE="$(cd "$(dirname "$0")/../.." && pwd)"
CASES="${*:-scan none badclass poweroff bgpump hotplug unplug le lecrowd lefail leoff conn connfail connbad hog hogreject intel intel2hc inteltlv intelwsp intelunshipped intelslow intelretry intelhogstall}"
source "$HERE/tools/usbredir/common.sh"
BASEW="nokbd nosched vfs"
SCHED_WORDS="nokbd vfs"
printf 'echo ==START==\nsleep 2\ncat /proc/bluetooth\necho scan > /dev/btctl\nsleep 4\ncat /proc/bluetooth\ncat /dev/btctl\necho ==END==\n' > "$T/bt.sh"
printf 'echo ==START==\nsleep 2\necho power off > /dev/btctl\necho scan > /dev/btctl\nsleep 2\ncat /proc/bluetooth\necho ==END==\n' > "$T/bt_off.sh"
printf 'echo ==START==\nsleep 1\necho scan > /dev/btctl\nsleep 5\necho ==END==\n' > "$T/bt_bg.sh"
printf 'echo ==START==\nsleep 10\ncat /proc/bluetooth\necho scan > /dev/btctl\nsleep 4\ncat /proc/bluetooth\necho ==END==\n' > "$T/bt_hot.sh"
printf 'echo ==START==\nsleep 1\ncat /proc/bluetooth\ncat /dev/btctl\necho ==END==\n' > "$T/bt_unp.sh"
printf 'echo ==START==\nsleep 2\necho scan > /dev/btctl\nsleep 4\necho lescan > /dev/btctl\nsleep 3\ncat /proc/bluetooth\necho lestop > /dev/btctl\nsleep 1\ncat /proc/bluetooth\necho ==END==\n' > "$T/bt_le.sh"
printf 'echo ==START==\nsleep 2\necho lescan > /dev/btctl\nsleep 2\ncat /proc/bluetooth\necho ==END==\n' > "$T/bt_lefail.sh"
printf 'echo ==START==\nsleep 2\necho power off > /dev/btctl\necho lescan > /dev/btctl\nsleep 2\ncat /proc/bluetooth\necho ==END==\n' > "$T/bt_leoff.sh"
printf 'echo ==START==\nsleep 2\necho lescan > /dev/btctl\nsleep 3\necho connect C0:11:22:33:44:55 > /dev/btctl\nsleep 2\ncat /proc/bluetooth\necho disconnect > /dev/btctl\nsleep 2\ncat /proc/bluetooth\necho ==END==\n' > "$T/bt_conn.sh"
printf 'echo ==START==\nsleep 2\necho scan > /dev/btctl\nsleep 4\necho lescan > /dev/btctl\nsleep 3\necho connect DE:AD:BE:EF:00:07 > /dev/btctl\necho connect 00:00:00:00:00:01 > /dev/btctl\necho connect nonsense > /dev/btctl\nsleep 1\ncat /proc/bluetooth\necho ==END==\n' > "$T/bt_connbad.sh"
printf 'echo ==START==\nsleep 2\necho lescan > /dev/btctl\nsleep 3\necho pair C0:11:22:33:44:55 > /dev/btctl\nsleep 10\ncat /proc/bluetooth\ncat /proc/inputdiag\ncat /etc/btbond\necho ==MID==\necho disconnect > /dev/btctl\nsleep 2\ncat /proc/bluetooth\necho connect C0:11:22:33:44:55 > /dev/btctl\nsleep 10\ncat /proc/bluetooth\necho forget C0:11:22:33:44:55 > /dev/btctl\ncat /proc/bluetooth\necho ==END==\n' > "$T/bt_hog.sh"
printf 'echo ==START==\nsleep 2\necho lescan > /dev/btctl\nsleep 3\necho pair C0:11:22:33:44:55 > /dev/btctl\nsleep 6\ncat /proc/bluetooth\necho ==END==\n' > "$T/bt_hogrej.sh"
printf 'echo ==START==\nsleep 1\ncat /proc/bluetooth\ncat /proc/cpus\nsleep 20\ncat /proc/bluetooth\ncat /proc/cpus\nsleep 60\ncat /proc/bluetooth\ncat /proc/cpus\necho ==END==\n' > "$T/bt_slow.sh"
printf 'echo ==START==\nsleep 2\ncat /dev/btctl\nsleep 3\ncat /dev/btctl\necho lescan > /dev/btctl\nsleep 3\necho pair C0:11:22:33:44:55 > /dev/btctl\nsleep 10\ncat /proc/bluetooth\necho ==END==\n' > "$T/bt_intelhog.sh"
printf 'echo ==START==\nsleep 2\ncat /dev/btctl\nsleep 3\ncat /proc/bluetooth\ncat /proc/usb\necho scan > /dev/btctl\nsleep 4\ncat /proc/bluetooth\ncat /dev/btctl\necho ==END==\n' > "$T/bt_intel.sh"
python3 -I tools/bt/mkibtfw.py "$T/ibt.sfi"
python3 -I tools/bt/mkibtfw.py "$T/ibtslow.sfi" 200000
bash tools/mkfsfi/mkfs.sh build "$T/d.img" 8000 /bin/ /t/ /etc/ /dev/ /lib/ /lib/firmware/ /lib/firmware/intel/ \
    /lib/firmware/intel/ibt-19-0-4.sfi="$T/ibt.sfi" /lib/firmware/intel/ibt-0190-0291.sfi="$T/ibt.sfi" /lib/firmware/intel/ibt-19-32-2.sfi="$T/ibtslow.sfi" /lib/firmware/intel/ibt-12-16.sfi="$T/ibt.sfi" \
    /bin/sh="$T/bin/sh.elf" /bin/sleep="$T/bin/sleep.elf" /bin/echo="$T/bin/echo.elf" /bin/cat="$T/bin/cat.elf" /proc/ \
    /t/bt.sh="$T/bt.sh" /t/bt_off.sh="$T/bt_off.sh" /t/bt_bg.sh="$T/bt_bg.sh" /t/bt_hot.sh="$T/bt_hot.sh" /t/bt_unp.sh="$T/bt_unp.sh" /t/bt_conn.sh="$T/bt_conn.sh" /t/bt_connbad.sh="$T/bt_connbad.sh" /t/bt_le.sh="$T/bt_le.sh" /t/bt_lefail.sh="$T/bt_lefail.sh" /t/bt_leoff.sh="$T/bt_leoff.sh" /t/bt_hog.sh="$T/bt_hog.sh" /t/bt_hogrej.sh="$T/bt_hogrej.sh" /t/bt_slow.sh="$T/bt_slow.sh" /t/bt_intel.sh="$T/bt_intel.sh" /t/bt_intelhog.sh="$T/bt_intelhog.sh" > "$T/mkfs2.txt" 2>&1 || { tail "$T/mkfs2.txt"; exit 1; }
for c in $CASES; do
    case "$c" in
    scan)
        GARGS="--bt normal" run bt btdongle boot bt.sh
        chk bt "driver bound" 'driver=btusb'
        chk bt "reset ok" 'bt: hci reset ok'
        chk bt "controller address" 'bt: addr 00:1A:7D:DA:71:13'
        chk bt "version line" 'bt: version hci=9 mfr=0x2'
        chk bt "proc ready" 'state ready'
        chk bt "proc controller" 'controller 00:1A:7D:DA:71:13'
        chk bt "three unique devices" 'devices 3'
        chk bt "audio device with rssi" 'dev AA:BB:CC:00:00:01 -40 audio'
        chk bt "phone device" 'dev 11:22:33:44:55:66 ? phone'
        chk bt "extended name" 'dev DE:AD:BE:EF:00:07 -60 computer Test Laptop'
        chk bt "btctl status" 'power on state ready devices 3'
        grep -aq 'bt violations=0' "$T/bt.gadget" && ok "bt: model saw no malformed command" || bad "bt: model violations"
        panics bt
        ;;
    none)
        run btn btdongle none bt.sh
        nochk btn "no controller line" 'bt: hci reset ok'
        chk btn "proc state none" 'state none'
        chk btn "no devices" 'devices 0'
        panics btn
        ;;
    badclass)
        run btb btdongle-badclass boot bt.sh
        nochk btb "wrong protocol not bound" 'driver=btusb'
        nochk btb "no controller line" 'bt: hci reset ok'
        panics btb
        ;;
    poweroff)
        run btp btdongle boot bt_off.sh
        chk btp "ready" 'bt: hci reset ok'
        chk btp "power off in proc" 'power off'
        chk btp "no devices while off" 'devices 0'
        grep -aq 'command 0401' "$T/btp.gadget" && bad "btp: inquiry sent while off" || ok "btp: no inquiry command sent while off"
        panics btp
        ;;
    bgpump)
        run btg btdongle boot bt_bg.sh
        chk btg "inquiry finished without any proc read" 'bt: inquiry done n=3'
        panics btg
        ;;
    hotplug)
        GARGS="--bt normal" run bth btdongle hot bt_hot.sh
        chk bth "bound after boot" 'driver=btusb'
        chk bth "reset ok" 'bt: hci reset ok'
        chk bth "three devices after hotplug" 'devices 3'
        panics bth
        ;;
    unplug)
        GARGS="--bt normal" REPLUG_WAIT='command 0c45' run btu btdongle replug bt_unp.sh
        chk btu "bound" 'driver=btusb'
        chk btu "detach noticed" 'bt: detached'
        chk btu "state none after unplug" 'state none'
        panics btu
        ;;
    le)
        GARGS="--bt normal" run btl btdongle boot bt_le.sh
        grep -aq 'bt: command 0c01 params=ffffffffff1f0020' "$T/btl.gadget" && ok "btl: event mask command sent in init" || bad "btl: event mask command sent in init"
        grep -aq 'bt: command 200b params=01600030000000' "$T/btl.gadget" && ok "btl: le scan params sent" || bad "btl: le scan params sent"
        grep -aq 'bt: command 200c params=0100' "$T/btl.gadget" && ok "btl: le scan enable sent" || bad "btl: le scan enable sent"
        chk btl "one le scan started" 'lescans 1'
        chk btl "five le reports parsed" 'lereports 5'
        chk btl "classic and le devices merged" 'devices 6'
        chk btl "classic device kept" 'dev DE:AD:BE:EF:00:07 -60 computer Test Laptop'
        chk btl "le keyboard with name, class and updated rssi" 'dev C0:11:22:33:44:55 -42 input BLE Keyboard'
        chk btl "le scan response merged into advertiser" 'dev F1:00:00:00:00:01 -68 other Tag F1'
        chk btl "second report of a pair" 'dev F2:00:00:00:00:02 -80 other Thermo'
        chk btl "random address marked" 'le C0:11:22:33:44:55 random'
        chk btl "public address marked" 'le F1:00:00:00:00:01 public'
        nochk btl "classic device not marked le" 'le DE:AD:BE:EF:00:07'
        chk btl "state scanning-free after stop" 'state ready'
        grep -aq 'lescanning=0 leenables=1,0' "$T/btl.gadget" && ok "btl: model saw enable then disable" || bad "btl: model enable/disable order"
        grep -aq 'bt violations=0' "$T/btl.gadget" && ok "btl: model saw no malformed command" || bad "btl: model violations"
        panics btl
        ;;
    lecrowd)
        # 70 nameless random advertisers fill the 64-entry table, then a HID mouse must still get in.
        GARGS="--bt lecrowd" run btc btdongle boot bt_le.sh
        chk btc "all crowd and mouse reports parsed" 'lereports 72'
        chk btc "table full at its capacity" 'devices 64'
        chk btc "mouse found with name and input class" 'dev C0:AA:BB:CC:DD:EE -61 input Test Mouse'
        chk btc "mouse marked le random" 'le C0:AA:BB:CC:DD:EE random'
        nochk btc "oldest crowd entry was evicted" 'dev 5A:00:00:00:00:00 '
        chk btc "newest crowd entry kept" 'dev 5A:00:00:00:00:45 '
        grep -aq 'bt violations=0' "$T/btc.gadget" && ok "btc: model saw no malformed command" || bad "btc: model violations"
        panics btc
        ;;
    lefail)
        GARGS="--bt lefail" run btf btdongle boot bt_lefail.sh
        chk btf "ready" 'bt: hci reset ok'
        chk btf "no le scan counted after refusal" 'lescans 0'
        chk btf "no reports" 'lereports 0'
        panics btf
        ;;
    leoff)
        GARGS="--bt normal" run bto btdongle boot bt_leoff.sh
        chk bto "ready" 'bt: hci reset ok'
        chk bto "power off in proc" 'power off'
        grep -aq 'command 200c' "$T/bto.gadget" && bad "bto: le scan sent while off" || ok "bto: no le scan command sent while off"
        panics bto
        ;;
    conn)
        GARGS="--bt normal" run btc btdongle boot bt_conn.sh
        grep -aq 'bt: command 200d' "$T/btc.gadget" && ok "btc: create connection sent" || bad "btc: create connection not sent"
        chk btc "link up with address and handle" 'link connected C0:11:22:33:44:55 0x0041'
        chk btc "one link counted" 'linkups 1'
        chk btc "link gone after disconnect" 'link none'
        grep -aq 'lescanning=0 leenables=1,0 conns=0' "$T/btc.gadget" && ok "btc: scan stopped before connect, link closed" || bad "btc: model state after connect/disconnect"
        grep -aq 'bt violations=0' "$T/btc.gadget" && ok "btc: model saw no malformed command" || bad "btc: model violations"
        panics btc
        ;;
    connfail)
        GARGS="--bt connfail" run btx btdongle boot bt_conn.sh
        chk btx "failed link counted" 'linkfail 1'
        chk btx "no link" 'link none'
        nochk btx "never up" 'link connected'
        panics btx
        ;;
    connbad)
        GARGS="--bt normal" run bty btdongle boot bt_connbad.sh
        chk bty "le devices known" 'le C0:11:22:33:44:55 random'
        grep -aq 'bt: command 200d' "$T/bty.gadget" && bad "bty: create connection sent for a bad target" || ok "bty: classic, unknown and malformed targets never reach the controller"
        chk bty "no link" 'link none'
        panics bty
        ;;
    hog)
        GARGS="--bt hog" run bth2 btdongle boot bt_hog.sh
        chk bth2 "pairing started and link up" 'link connected C0:11:22:33:44:55'
        grep -aq 'btperi: pairing random exchange ok' "$T/bth2.gadget" && ok "bth2: peripheral verified our confirm and random" || bad "bth2: pairing exchange"
        grep -aq 'bt: encryption on via stk' "$T/bth2.gadget" && ok "bth2: link encrypted with the stk" || bad "bth2: no stk encryption"
        chk bth2 "bond stored" 'bt: ble bonded'
        chk bth2 "hid ready" 'bt: ble hid ready k='
        chk bth2 "acl counters: tx ok, no tx failure, rx seen" 'bleacl [1-9][0-9]* 0 0 [1-9]'
        grep -aq 'btperi: notifications enabled handle 10' "$T/bth2.gadget" && ok "bth2: notifications switched on" || bad "bth2: notifications"
        chk bth2 "ble session active" 'blestate 5'
        chk bth2 "one bond" 'bonds 1'
        chk bth2 "hid slot registered" 'blehid 1'
        chk bth2 "three notifications reached the hid path" 'blereports 3'
        chk bth2 "keyboard notification typed a key" 'hid keys=[1-9]'
        chk bth2 "mouse notification moved the pointer" 'moves=[1-9]'
        chk bth2 "bond file persisted with magic" 'BOND'
        grep -aq 'bt: encryption on via ltk' "$T/bth2.gadget" && ok "bth2: reconnect encrypted with the stored ltk" || bad "bth2: no ltk reconnect"
        grep -aq 'bt violations=0' "$T/bth2.gadget" && ok "bth2: model saw no malformed command" || bad "bth2: model violations"
        chk bth2 "forget drops the bond" 'bonds 0'
        panics bth2
        ;;
    hogreject)
        GARGS="--bt hogreject" run bthr btdongle boot bt_hogrej.sh
        chk bthr "pairing refused" 'bt: ble failed why=1'
        chk bthr "failed state shown" 'blestate 6'
        chk bthr "no bond" 'bonds 0'
        chk bthr "no hid" 'blehid 0'
        panics bthr
        ;;
    intel)
        BASEW="$SCHED_WORDS" GARGS="--bt intel --bt-fw $T/ibt.sfi" run bti btintel boot bt_intel.sh
        chk bti "exact name tried first" 'bt: intel firmware missing: /lib/firmware/intel/ibt-19-32-1.sfi'
        chk bti "shared hrp image used as fallback" 'intelfw ibt-19-0-4.sfi'
        chk bti "firmware loaded" 'bt: intel firmware loaded'
        chk bti "controller reset after boot" 'bt: hci reset ok'
        chk bti "proc reports ok" 'intel ok'
        chk bti "proc shows loader done" 'intelstate 9'
        chk bti "proc counts acknowledged fragments" 'intelacks [1-9]'
        chk bti "proc shows no send error" 'intelsend 0'
        chk bti "download acks arrived on the bulk pipe" 'intelbulk [1-9]'
        chk bti "usb listing names the controller bluetooth" '8087:0026.*kind=bluetooth'
        chk bti "scan works on the booted controller" 'devices 3'
        grep -aq 'btintel: firmware download complete' "$T/bti.gadget" && ok "bti: model received the whole image over bulk" || bad "bti: download not completed"
        grep -aq 'btintel: reset to operational boot=00a1b2c3' "$T/bti.gadget" && ok "bti: reset carried the boot parameter from the image" || bad "bti: no reset with boot parameter"
        grep -aq 'secure send arrived on the control pipe' "$T/bti.gadget" && bad "bti: secure send used the control pipe" || ok "bti: no secure send on the control pipe"
        grep -aq 'bt violations=0' "$T/bti.gadget" && ok "bti: model saw no malformed command" || bad "bti: model violations"
        panics bti
        ;;
    intel2hc)
        # Dual-xHCI regression: second idle controller must not steal btusb.pump onto an empty endpoint table.
        BASEW="$SCHED_WORDS" REDIR_BUS="x0.0" XHCI2="-device qemu-xhci,id=x1" GARGS="--bt intel --bt-fw $T/ibt.sfi" run bti2 btintel boot bt_intel.sh
        chk bti2 "firmware loaded with second xhci present" 'bt: intel firmware loaded'
        chk bti2 "controller reset after boot" 'bt: hci reset ok'
        chk bti2 "proc reports ok" 'intel ok'
        chk bti2 "proc shows loader done" 'intelstate 9'
        chk bti2 "proc counts acknowledged fragments" 'intelacks [1-9]'
        chk bti2 "proc shows no send error" 'intelsend 0'
        chk bti2 "download acks arrived on the bulk pipe" 'intelbulk [1-9]'
        chk bti2 "scan works on the booted controller" 'devices 3'
        nochk bti2 "no stale attach across controller probe" 'bt: second controller ignored'
        grep -aq 'btintel: firmware download complete' "$T/bti2.gadget" && ok "bti2: model received the whole image over bulk" || bad "bti2: download not completed"
        grep -aq 'bt violations=0' "$T/bti2.gadget" && ok "bti2: model saw no malformed command" || bad "bti2: model violations"
        panics bti2
        ;;
    inteltlv)
        BASEW="$SCHED_WORDS" GARGS="--bt inteltlv --bt-fw $T/ibt.sfi" run btt btintel boot bt_intel.sh
        chk btt "tlv name from cnvi and cnvr" 'intelfw ibt-0190-0291.sfi'
        chk btt "firmware loaded" 'bt: intel firmware loaded'
        chk btt "proc reports ok" 'intel ok'
        chk btt "scan works on the booted controller" 'devices 3'
        grep -aq 'bt violations=0' "$T/btt.gadget" && ok "btt: model saw no malformed command" || bad "btt: model violations"
        panics btt
        ;;
    intelwsp)
        # Intel 8265 (HP EliteBook): legacy words 0x06120C37, image named by dev_revid from Read Boot Params.
        BASEW="$SCHED_WORDS" GARGS="--bt intelwsp --bt-fw $T/ibt.sfi" run btw btintel boot bt_intel.sh
        chk btw "wsp name from variant and dev_revid" 'intelfw ibt-12-16.sfi'
        chk btw "firmware loaded" 'bt: intel firmware loaded'
        chk btw "proc reports ok" 'intel ok'
        chk btw "scan works on the booted controller" 'devices 3'
        grep -aq 'btintel: read boot params' "$T/btw.gadget" && ok "btw: model answered read boot params" || bad "btw: boot params never asked"
        grep -aq 'btintel: firmware download complete' "$T/btw.gadget" && ok "btw: model received the whole image over bulk" || bad "btw: download not completed"
        grep -aq 'bt violations=0' "$T/btw.gadget" && ok "btw: model saw no malformed command" || bad "btw: model violations"
        panics btw
        ;;
    intelunshipped)
        GARGS="--bt intelunshipped --bt-fw $T/ibt.sfi" run btm btintel boot bt.sh
        chk btm "missing file named" 'bt: intel firmware missing: /lib/firmware/intel/ibt-20-9-1.sfi'
        chk btm "proc reports missing" 'intel missing'
        chk btm "proc names the wanted file" 'intelfw ibt-20-9-1.sfi'
        chk btm "controller left off" 'state none'
        nochk btm "no hci reset on a bootloader" 'bt: hci reset ok'
        grep -aq 'bt violations=0' "$T/btm.gadget" && ok "btm: model saw no stray command" || bad "btm: model violations"
        panics btm
        ;;
    intelretry)
        BASEW="$SCHED_WORDS" GARGS="--bt intelretry --bt-fw $T/ibt.sfi" run btr btintel boot bt_intel.sh
        chk btr "first download attempt failed on the status" 'bt: intel load failed code,state: 1 '
        chk btr "download restarted from the beginning" 'bt: intel download restart: 1'
        chk btr "firmware loaded after the restart" 'bt: intel firmware loaded'
        chk btr "proc reports ok" 'intel ok'
        chk btr "proc shows loader done" 'intelstate 9'
        chk btr "scan works on the booted controller" 'devices 3'
        grep -aq 'btintel: rejecting the first download attempt' "$T/btr.gadget" && ok "btr: model rejected the first attempt" || bad "btr: model never rejected an attempt"
        grep -aq 'btintel: firmware download complete' "$T/btr.gadget" && ok "btr: model received the whole image on the second attempt" || bad "btr: download not completed"
        grep -aq 'bt violations=0' "$T/btr.gadget" && ok "btr: model saw no malformed command" || bad "btr: model violations"
        panics btr
        ;;
    intelslow)
        BASEW="$SCHED_WORDS" GARGS="--bt intelslow --bt-fw $T/ibtslow.sfi" QTIMEOUT=230 QWAIT=220 run bts btintel boot bt_slow.sh
        chk bts "slow image named" 'intelfw ibt-19-32-2.sfi'
        chk bts "shell ran while the download was in flight" 'intelstate [1-8][^0-9]*$'
        chk bts "firmware loaded" 'bt: intel firmware loaded'
        chk bts "proc reports ok" 'intel ok'
        chk bts "proc shows loader done" 'intelstate 9'
        grep -aq 'btintel: firmware download complete' "$T/bts.gadget" && ok "bts: model received the whole image" || bad "bts: download not completed"
        nochk bts "no hang watchdog report" 'hang: detected\|hang: cpu\|soft lockup'
        grep -a 'busy=' "$T/bts.klar" | head -4 | sed 's/^/        bts: /'
        grep -aq 'bt violations=0' "$T/bts.gadget" && ok "bts: model saw no malformed command" || bad "bts: model violations"
        panics bts
        ;;
    intelhogstall)
        # r1733 (Surface AX201): bulk IN stalls across the firmware boot; ACL data must still arrive after link-up.
        BASEW="$SCHED_WORDS" GARGS="--bt intelhogstall --bt-fw $T/ibt.sfi" run btis btintel boot bt_intelhog.sh
        chk btis "firmware loaded" 'bt: intel firmware loaded'
        grep -aq 'bt: bulk-in halted after the firmware boot' "$T/btis.gadget" && ok "btis: model halted bulk in at the boot" || bad "btis: model never halted bulk in"
        grep -aq 'bt: bulk-in halt cleared' "$T/btis.gadget" && ok "btis: driver cleared the halt on the device" || bad "btis: halt never cleared"
        chk btis "ring found halted and healed" 'blebulk 1 [0-9]* [0-9]* [1-9][0-9]* [1-9][0-9]* 1$'
        chk btis "acl counters: tx ok, no tx failure, rx seen" 'bleacl [1-9][0-9]* 0 0 [1-9]'
        chk btis "bond stored" 'bt: ble bonded'
        chk btis "hid ready" 'bt: ble hid ready k='
        grep -aq 'bt violations=0' "$T/btis.gadget" && ok "btis: model saw no malformed command" || bad "btis: model violations"
        panics btis
        ;;
    esac
done
printf '\nBTQEMU: %d ok, %d fail\n' "$pass" "$fail"
[ "$fail" = 0 ]
