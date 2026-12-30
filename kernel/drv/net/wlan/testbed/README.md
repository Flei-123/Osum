# net/wlan/testbed

Model of an Intel 8265 and of an access point in RAM, for QEMU. Only linked when the test bed is enabled; the standard
kernel does not include it. The native driver and the real iwlwifi (compat mode) run against the same model.

- `bedwire.fi`, `bedcq.fi`, `bedfh.fi`: hook registry users, boot words, set-up.
- `iwl_fake.fi`, `iwl_fakemac.fi`, `iwl_fakeict.fi`: register window and interrupts. `iwl_fakefw.fi`, `iwl_fakecmd.fi`: firmware
  start and command answers. `iwl_fakescan.fi`, `iwl_fakephy.fi`, `iwl_faketx.fi`, `iwl_fakehdr.fi`: format checks.
- `iwl_fakelink.fi`: association, station, quota and time event. Frames leave only in air time, and the firmware asserts when
  the driver takes an access point apart in the wrong order. `iwl_fakeq.fi`: data queues, frames that wait, flush.
- `iwl_fakeap.fi`, `iwl_fakeap_frames.fi`: the access point; `fakenoauth` ignores the station, `fakenodhcp` gives no address.
- `drvfakemmio.fi`, `lkwifi_hw.fi`: the model behind the Linux driver.
- Gates: iwlfh, usbwlan, wlan-auto, wlan-rejoin, wlan-net, wlan-rekey, wlan-dns, wlan-bulk, wlan-flap, wlanguard, lkpiiwl (manifest: tools/qa/gates.tsv)
- Parent layout: kernel/README.md
