# kernel/drv/hid

Input drivers: PS/2, USB HID report path, I2C-HID touchpads.

- `i2chid.fi` I2C-HID host (DesignWare controllers from PCI or ACPI), AML candidate scan, poll loop, simulators.
- `i2camd.fi` ACPI walk for AMD DesignWare controllers and the AMDI0030 GPIO block base.
- `amdgpio.fi` pinctrl-amd pad sampling of the touchpad attention line (no interrupt vector); falls back to plain polling.
- Gates: `tools/i2csim`, `tools/i2camd`, `tools/touchsim`, `tools/classes`. Real-hardware dump: `docs/hwsnap.md`.
