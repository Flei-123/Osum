# hwsnap

Offline diagnostic snapshot for machines without network.

Run in a terminal of the live system: `sh /bin/hwsnap` (takes about 25 s).

Writes `/var/jarvis/hwsnap.txt` (copy at `/esp/hwsnap.txt`, an OFS directory, not the FAT partition): version, cmdline, hwid, cpus, clock, meminfo, stat, interrupts, schedstat, sysmon, thermal, battery, pci, pcie, usb, usbsum, inputdevs, inputdiag, touchev, hiddesc, hotkeys, acpi (HID list, SCI counters), drivers, net, pressure, softirqs, lspci, ps (twice, 20 s apart), klog.

Prints a digest to the screen (xHCI state, i2c controllers, PS/2 and I2C input counters, SCI storm counters, AMD and i2c-hid ACPI IDs). Photograph the digest.

The stick root is OFS: the full file is readable later over the bridge or from another OrientOS machine, not from Windows.

## I2C touchpad block (AMD and Intel)

`/proc/inputdevs` (section `inputdevs` in the file) lists, one line each:
- `i2c_ctrls= i2c_devs= i2c_aml= hid_devs=` head line.
- `amdN node= hid= uid= sta= base= irq= mmio= comp= hcnt= lcnt= src=`: every ACPI-enumerated DesignWare controller (AMDI0010, AMDI0510, AMD0010, AMDI0019, INT33C2/3, INT3432/3, 80860F41) with its `_CRS` base and IRQ. `comp=0x44570140` means the register file answered and the controller is used; any other value (0xffffffff, 0x0) means the address is not a DesignWare block; `sta=0x00` means firmware disabled it; `mmio=0x00000000` means it was not mapped. `src=aml` timing from `FMCN`, `calc` computed for a 150 MHz clock, `def` driver default.
- `ctrlN bdf= id= mmio= state= timeout= abort= probes=`: registered controllers (`bdf=0xac00NN` = ACPI-enumerated AMD record NN, `id=0x1022....` AMD vendor).
- `devN ctrl= adr= kind= slot= vid= pid= state= via=`: touchpads/touch screens found; `candN`: PCI candidates that were checked.
- `i2chid: aml n=... cand=... ctrl=... adr=... hreg=...` in the klog section: touchpad candidates from the namespace; `ctrl=0xff` means its I2cSerialBus ResourceSource did not resolve to a registered controller.

The digest prints these lines (`inputdevs: amd`, `ctrl`, `dev`, `cand`, `i2chid: aml`) plus the AMD/ELAN/SYNA/PNP0C50 ACPI IDs: one photo of the screen is enough to tell whether the touchpad controller exists, where it is mapped, and which slave address and HID register the firmware names.
