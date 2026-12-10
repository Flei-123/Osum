# net/wlan/testbed

Fake iwl firmware, fake CSR window and fake AP for the Wi-Fi test bed. Only linked when the test bed is enabled; the standard kernel does not include it.

- Files: wlanbed hook registry users: bedwire.fi, bedcq.fi, bedfh.fi, iwl_fake*.fi, drvfakemmio.fi, lkwifi_hw.fi
- Gates: iwlfh, usbwlan, wlan, wlan-dns, wlan-bulk, wlan-flap, wlanguard, lkpiiwl (manifest: tools/qa/gates.tsv)
- Parent layout: kernel/README.md
