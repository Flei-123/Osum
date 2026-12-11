# tools/touchlenovo

Gate `touchlenovo`: the real ThinkBook 15 G4 ABA (21DL) firmware tables (`tools/acpi/real/lenovo-21dl`) against the AML
HID-I2C scan. The BIOS byte `TPID` (`OGNS`, a SystemMemory region above 3 GiB) is placed by a QEMU loader
(`tools/touchhp/nvs.py`), the AMD DesignWare controller at 0xFEDC2000 is the `i2camdsim` software model.

- Why it exists: every touchpad variant has `_STA = (TPOS >= 0x60) & (TPID == n)` and only `\_SB.PCI0._INI` -> `\OSTP`
  writes `TPOS`. Before the scan ran that `_INI`, all eight nodes read absent.
- Run: `bash tools/touchlenovo/run.sh` (`TOUCHLENOVO_IMG=<kernel.mb>` skips the build). Listed in `tools/qa/gates.tsv`.
- Counter-checks: TPID=6 selects the ELAN variant only, TPID=0 selects none (AMD forced read).
- Related: `tools/i2camd` (synthetic SSDTs of the same patterns), `kernel/drv/hid/i2chid/i2chid_bridge.fi`.
