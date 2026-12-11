# tools/touchlenovo

Gate `touchlenovo`: the real ThinkBook 15 G4 ABA (21DL) firmware tables (`tools/acpi/real/lenovo-21dl`) against the AML
HID-I2C scan, with the AMD DesignWare controller at 0xFEDC2000 as the `i2camdsim` software model.

- Why it exists: every touchpad variant has `_STA = (TPOS >= 0x60) & (TPID == n)` and only `\_SB.PCI0._INI` -> `\OSTP`
  writes `TPOS`. Before the scan ran that `_INI` (and before the interpreter stopped running the `Else` of a taken `If`),
  all eight nodes read absent. The gate checks the OS detection result (`TPOS=0x0070`), the `_CRS`/`_DSM` data of
  `TPDD` (SYNA2BA6: controller 0, slave 0x2c, descriptor register 0x20) and that the touchpad binds.
- Limit: the BIOS byte `TPID` (`OGNS`, above 3 GiB) reads 0 in this QEMU setup, so the variant selection itself is not
  tested; the AMD fallback (`forced=1`) does the binding here. Synthetic cases for `_STA` chains: `tools/i2camd`.
- Run: `bash tools/touchlenovo/run.sh` (`TOUCHLENOVO_IMG=<kernel.mb>` skips the build, `TOUCHLENOVO_KEEP=<dir>` keeps
  the serial logs). Listed in `tools/qa/gates.tsv`.
