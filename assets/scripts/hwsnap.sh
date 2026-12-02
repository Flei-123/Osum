OUT=/var/jarvis/hwsnap.txt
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
for c in "class=0x02:NET/WLAN" "class=0x03:GPU" "class=0x0403:AUDIO" "class=0x0401:AUDIO" "class=0x0d11:BLUETOOTH" "class=0x0c03:USB-CTRL" "class=0x0108:NVME" "class=0x0106:SATA" "class=0x0280:WLAN"; do
  echo "[${c#*:}]" >> $OUT
  grep "${c%%:*}" /tmp/hwsnap.pci >> $OUT
done
cp $OUT /esp/hwsnap.txt 2>/dev/null
echo "--- digest: photograph this screen ---"
echo "[NET/WLAN]"; grep "class=0x02" /tmp/hwsnap.pci
echo "[GPU]"; grep "class=0x03" /tmp/hwsnap.pci
echo "[AUDIO]"; grep "class=0x040" /tmp/hwsnap.pci
echo "[BT/USB-ids]"; grep "class=0x0d11" /tmp/hwsnap.pci
for k in controller usbsum i2c_ctrls "inputdevs: amd" "inputdevs: ctrl" "inputdevs: dev" "inputdevs: cand" "i2chid: aml" "ps2 present" "i2c present" scix AMD PNP0C50 ACPI0C50 MSFT0001 ELAN SYNA "idle: awake" ; do
  grep "$k" $OUT
done
echo "--- full report: $OUT ($(wc -c < $OUT) bytes) ---"
