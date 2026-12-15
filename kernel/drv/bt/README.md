# kernel/drv/bt

USB Bluetooth host driver, split by responsibility (each file <= ~260 lines).

- `btusb.fi`: USB entry points (`attach`, `unplug_*`, `on_controller`, `pump`, `service`), bring-up sequencing and deferred retry. Called from `kernel/usb/usb/usbdev.fi` and `usbbind.fi`.
- `btbase.fi`: state slot indices (`C_*`), shared constants and buffers. `btstate.fi`: accessors over the state table.
- `btpump.fi`: HCI transport (send, drain events, wait for Command Complete/Status). The only place that polls the bulk pipe while waiting.
- `btinit.fi`: HCI init sequence. `btscan.fi`: inquiry and LE scan. `btconn.fi`: LE connect/disconnect/forget. `btevent.fi`: event routing.
- `btctl.fi`: `/dev/btctl` command parser (called through `fs/procbt.fi`).
- `btintel_drv.fi`, `btintelfw.fi`: Intel bootloader firmware download (`loader_step`, retry up to `LOAD_RETRY_MAX`) and firmware file lookup. SfP/WsP (8260/8265, legacy hw_variant 0x0B/0x0C) first send Read Boot Params (0xFC0D); the image is `ibt-<variant>-<dev_revid>.sfi` as in Linux `btintel_get_fw_name`. Pure protocol parts live in `lib/bt/intel.fi` and `intelload.fi`.
- `btbulkev.fi`: owns the single bulk-IN transfer of the controller. In the Intel bootloader the Command Complete events of the 0xFC09 download fragments arrive here (as in Linux `btusb_recv_bulk_intel`), later the same pipe carries ACL data. A halted ring (STALL/transaction error) is healed on the next rearm (Reset Endpoint, CLEAR_FEATURE(HALT), Set TR Dequeue) and `btacl.arm` restarts the TRB at every link-up (r1733, Surface AX201). `/proc/bluetooth`: `errsite <site> <cc>` names the last `C_ERRS` counting point (`btbase.ERR_*`), `blebulk` shows queued/seq/last cc/restarts/halts/heal cc.
- `btacl.fi`: ACL receive/transmit on top of `btbulkev`.
- `btlink.fi`, `btbondfile.fi`, `btlog.fi`, `btblelog.fi`: BLE session driver (pair or re-encrypt, GATT, HID registration, stall timeout), bond storage, klog lines (Intel firmware in `btlog.fi`, one line per link/pairing/GATT/HID step in `btblelog.fi`).
- `btreconn.fi`: background LE scan while bonds exist and nothing is connected; a connectable advert from a bonded peer (matched in `btevent.fi`) triggers the reconnect from the periodic service with a backoff of 3 s ... 48 s; an explicit Disconnect holds reconnects off for 30 s.
- `connect <addr>` (alias `pair`) always runs the session: pairing when there is no bond, re-encryption with the stored LTK otherwise; the peer comes from the scan table or, when the table was cleared, from the bond list.
- Download failures (status, send error, idle timeout) restart the download from the version query through the deferred-retry path (Linux resets to the bootloader and retries, bug 216936); a re-attach of the USB device starts from scratch anyway.
- Tests: `bash tools/bt/run.sh` (host oracles), `bash tools/bt/qemu.sh` (kernel against the USB Bluetooth model), `bash tools/bt/settings.sh`.
