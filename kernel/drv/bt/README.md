# kernel/drv/bt

USB Bluetooth host driver.

- `btusb.fi`: attach, HCI init, scan/LE/connect commands, Intel firmware download driver (`loader_step`).
- `btbulkev.fi`: owns the single bulk-IN transfer of the controller. In the Intel bootloader the Command Complete events of the 0xFC09 download fragments arrive here (as in Linux `btusb_recv_bulk_intel`), later the same pipe carries ACL data.
- Download failures (status, send error, idle timeout) restart the download from the version query up to `LOAD_RETRY_MAX` times through the deferred-retry path (Linux resets to the bootloader and retries, bug 216936); a re-attach of the USB device starts from scratch anyway.
- `btacl.fi`: ACL receive/transmit on top of `btbulkev`.
- `btlink.fi`, `btbondfile.fi`, `btlog.fi`: link state, bond storage, log lines.

Entry points: `usbdev.bt_start` (attach), `usbbind.service` and `procbt` (`pump`).
Tests: `tools/bt/run.sh` (host oracles), `tools/bt/qemu.sh` (kernel against `tools/usbredir/btmodel.py`; the model delivers fragment acknowledgements over bulk-IN only; case `intelretry` rejects the first download attempt).
