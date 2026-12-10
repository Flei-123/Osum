# kernel/bus

PCI/ACPI device discovery and the driver registry.

- `pci.fi`, `pcie.fi`, `ecam.fi` config-space access and the device table with sized BARs.
- `lpssid.fi` Intel LPSS I2C PCI ids; shared by `drvreg` (lpss-i2c row) and `i2chid` so SPI flash/PMT (class 0x0C80/0x1180) are never claimed as I2C.
- `pciassign.fi` gives Intel Tiger Lake LPSS functions (I2C, UART) a BAR0 when firmware left it at 0 (Surface Laptop Go); runs first in the device stage so `i2chid` and `sam` see the address.
- `drvreg.fi`, `drvdev.fi`, `drvclass.fi` builtin driver rows and `/proc/drivers`; `claim_pci` adds a row at run time (`sam-uart`).
- `drvstore.fi`, `drvlate.fi`, `drvinf.fi`, `drvfw.fi`, `drvhw.fi`, `drvinput.fi` driver store, package binding, hardware KSYMs, and rights-checked input/poll hooks.
- Gates: `drvstore`, `tiers`, `classes`, `devmgr`, `sam`.

`/proc/drivers` shows ` binding=<pkg> ms=<n>` on the `store=` line while a package bind is running; klog source `drvstore` records `bind begin`/`bind end`. A failed store bind adds ` rc=<n>` to its `/proc/drivers` line (X_* in `drvstore.fi`, else the module load/init code) and an L_ERROR klog line `bind failed pci id/rc:` (vendor<<16|device, rc); a refused firmware request logs `drvfw` `firmware request failed code:` (FW_* in `drvfw.fi`). Both survive in the persisted klog. PCI devices that want MMIO are forced to D0 before the module runs.

- `pcipm.fi`: boot-time PCIe power management (ASPM L1 + LTR per root/downstream port link, D3hot for allow-listed unclaimed
  Intel devices). Called from `init/stage_bus.fi` after the driver report, shown in `/proc/pcie` (`aspm=`, `d3hot=`),
  opt-out boot word `noaspm`. Gate: `tools/pcipm/run.sh`.
