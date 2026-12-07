# kernel/drv/bt

USB Bluetooth host driver.

- `btusb.fi`: attach, HCI init, scan/LE/connect commands, Intel firmware download driver (`loader_step`).
- `btbulkev.fi`: owns the single bulk-IN transfer of the controller. In the Intel bootloader the Command Complete events of the 0xFC09 download fragments arrive here (as in Linux `btusb_recv_bulk_intel`), later the same pipe carries ACL data.
- `btacl.fi`: ACL receive/transmit on top of `btbulkev`.
- `btlink.fi`, `btbondfile.fi`, `btlog.fi`: link state, bond storage, log lines.

Entry points: `usbdev.bt_start` (attach), `usbbind.service` and `procbt` (`pump`).
Tests: `tools/bt/run.sh` (host oracles), `tools/bt/qemu.sh` (kernel against `tools/usbredir/btmodel.py`; the model delivers fragment acknowledgements over bulk-IN only).
