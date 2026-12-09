# kernel/drv/hid/i2chid

I2C-HID touch pad / touch screen / pen driver, split out of `kernel/drv/hid/i2chid.fi` (pure move, the main file keeps
one-line wrappers for the exported functions).

- `i2chid_base.fi`: shared constants, state offsets and small helpers.
- `i2chid_aml.fi`: ACPI/AML discovery of I2C-HID candidates (`_CRS`, `_DSM` HID descriptor register).
- `i2chid_scan.fi`: AMD/DesignWare controller scan, simulated devices, self tests.
- `i2chid_poll.fi`: register transfers, probing, ALPS enable/read and the poll loop.

Callers: `kernel/init/stage_device.fi`, `kernel/init/bootusb.fi`, `kernel/drv/hid/inputwire.fi`, `kernel/fs/procfs/pfnode.fi`.
Gates: `touchhp`, `i2csim`, `touchsim`, `i2camd`, `alps`.

Diagnosis (`i2chid_diag.fi`): `/proc/inputdevs` controller lines carry `abrt_src` (last DesignWare IC_TX_ABRT_SOURCE, bit 0 = address not acknowledged), `abrt_all` (OR of all seen), `abrt_adr` (target address at the last abort), `fail_step` (1 descriptor read, 2 descriptor parse, 3 report read, 4 report parse, 5 no free slot) and `fail_adr` of the last failed `versuche()`.
