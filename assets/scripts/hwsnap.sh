OUT=/var/jarvis/hwsnap.txt
mkdir /var/jarvis 2>/dev/null
FIRST="version cmdline hwid cpus clock uptime meminfo stat interrupts schedstat sysmon thermal battery pci pcie usb usbsum inputdevs inputdiag touchev hiddesc hotkeys acpi drivers net/dev wlan pressure/cpu softirqs"
AGAIN="stat interrupts schedstat sysmon"
echo "hwsnap begin" > $OUT
for n in $FIRST; do
  echo "=== $n (t0)" >> $OUT
  cat /proc/$n >> $OUT
done
echo "=== lspci" >> $OUT
lspci >> $OUT
echo "=== ps (t0)" >> $OUT
ps >> $OUT
sleep 20
for n in $AGAIN; do
  echo "=== $n (t0+20s)" >> $OUT
  cat /proc/$n >> $OUT
done
echo "=== ps (t0+20s)" >> $OUT
ps >> $OUT
echo "=== klog" >> $OUT
cat /proc/klog >> $OUT
echo "hwsnap end" >> $OUT
echo "=== devices" >> $OUT
lspci > /tmp/hwsnap.pci
for c in "class=02:NET-WLAN" "class=03:GPU" "class=0403:AUDIO" "class=0401:AUDIO" "class=0d11:BLUETOOTH" "class=0c03:USB-CTRL" "class=0108:NVME" "class=0106:SATA"; do
  echo "[${c#*:}]" >> $OUT
  grep "${c%%:*}" /tmp/hwsnap.pci >> $OUT
done
cp $OUT /esp/hwsnap.txt 2>/dev/null
echo "--- digest: photograph this screen ---"
echo "[NET/WLAN]"; grep "class=02" /tmp/hwsnap.pci
echo "[GPU]"; grep "class=03" /tmp/hwsnap.pci
echo "[AUDIO]"; grep "class=040" /tmp/hwsnap.pci
echo "[BT/USB-ids]"; grep "class=0d11" /tmp/hwsnap.pci
echo "[SAM/BAT/LID]"
grep -E "^input: sam|^sam state|^sam\.(sum|acpi|state|fw|cand|uart\.(mode|ids|bdf|step|cf8|ecam|bar|clk|msr|rx|tx|err))|^sam\.bat\.(has|upd|fail|rem|full|ac)|^present=|acpiev: lid|^lid" $OUT | sort -u | head -28
echo "[HID/USB]"
grep -E "^hid keys|^hid mouse|^usbdev|^drv " $OUT | sort -u | head -12
for k in controller usbsum i2c_ctrls "inputdevs: amd" "inputdevs: ctrl" "inputdevs: dev" "inputdevs: cand" "inputdevs: gpio" "inputdevs: aml" "i2chid: aml" "r8169: chip" "ps2 present" "i2c present" scix AMD PNP0C50 ACPI0C50 MSFT0001 ELAN SYNA "idle: awake" ; do
  grep "$k" $OUT
done
echo "--- full report: $OUT ($(wc -c < $OUT) bytes) ---"
