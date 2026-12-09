# kernel/drv/hid/i2chid

I2C-HID touch pad / touch screen / pen driver, split out of `kernel/drv/hid/i2chid.fi` (pure move, the main file keeps
one-line wrappers for the exported functions).

- `i2chid_base.fi`: shared constants, state offsets and small helpers.
- `i2chid_aml.fi`: ACPI/AML discovery of I2C-HID candidates (`_CRS`, `_DSM` HID descriptor register).
- `i2chid_scan.fi`: AMD/DesignWare controller scan, simulated devices, self tests.
- `i2chid_poll.fi`: register transfers, probing, ALPS enable/read and the poll loop.
- `i2chid_simwacom.fi`: vendor tail of the simulated Wacom AES panel (touchhp gate: >1 KiB descriptor, 43 report IDs, >128 fields).

Callers: `kernel/init/stage_device.fi`, `kernel/init/bootusb.fi`, `kernel/drv/hid/inputwire.fi`, `kernel/fs/procfs/pfnode.fi`.
Gates: `touchhp`, `i2csim`, `touchsim`, `i2camd`, `alps`.

Diagnosis (`i2chid_diag.fi`): `/proc/inputdevs` controller lines carry `abrt_src` (last DesignWare IC_TX_ABRT_SOURCE, bit 0 = address not acknowledged), `abrt_all` (OR of all seen), `abrt_adr` (target address at the last abort), `fail_step` (1 descriptor read, 2 descriptor parse, 3 report read, 4 report parse, 5 no free slot) and `fail_adr` of the last failed `versuche()`.
`hdesc_reg/len/ver/rdlen` show the first rejected HID descriptor header per controller, `reset` the input reads until the
reset sentinel 0x0000 arrived (`timeout` after 100 ms), `sda_hold` the live IC_SDA_HOLD register. Device lines carry `rdlen`.
AML candidates whose `_STA` lacks the present bit are listed (`sta=`) but never probed.
