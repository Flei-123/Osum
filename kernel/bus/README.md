# kernel/bus

PCI/ACPI device discovery and the driver registry.

- `pci.fi`, `pcie.fi`, `ecam.fi` config-space access and the device table with sized BARs.
- `lpssid.fi` Intel LPSS I2C PCI ids; shared by `drvreg` (lpss-i2c row) and `i2chid` so SPI flash/PMT (class 0x0C80/0x1180) are never claimed as I2C.
- `pciassign.fi` gives Intel Tiger Lake LPSS functions (I2C, UART) a BAR0 when firmware left it at 0 (Surface Laptop Go); runs first in the device stage so `i2chid` and `sam` see the address.
- `drvreg.fi`, `drvdev.fi`, `drvclass.fi` builtin driver rows and `/proc/drivers`; `claim_pci` adds a row at run time (`sam-uart`).
- `drvstore.fi`, `drvlate.fi`, `drvinf.fi`, `drvfw.fi`, `drvhw.fi`, `drvinput.fi` driver store, package binding, hardware KSYMs, and rights-checked input/poll hooks. `modctx.fi` holds what a module call runs as (package record, PCI function), per task: every call into a module goes through `modctx.enter`/`leave` (test: part E of `tools/drvrequires/run.sh`). A module reaches the config space of its own function only, plus a read-only view of the host bridge and ISA bridge (`drvhw.platcfg_read`).
- Boot-loop protection (`drvguard.fi`): no driver code from disk runs before the attempt is recorded and flushed (`/var/lib/drvguard/binding/<name>`, then `unproven/` once the bind returned). The record goes away after the machine survived 30 s or shut down / rebooted / suspended in order (`drvguard.confirm`). A record found at boot locks the package (`locked/<name>`): `binding` blames that one alone, `unproven` without any `binding` is a strike for all of them (`suspect/<name>`): they bind once more, and only a second start in a row that ends early locks them, because a power cut looks the same as a crash. A locked driver is skipped like a banned one (the next candidate or the builtin driver takes the device), shows in the boot report, klog, `/proc/drivers`, `drvctl list` and a notification card, and only `drvctl retry <name>` releases it, loading it at once. If the record cannot be written, nothing binds (`bind=failed rc=28`). Covers store packages (`bind_pci`) and app modules (`drvloose.fi`); tested by `tools/drvstore/guard.part.sh`.
- A bind also has a deadline (`diag/bindwatch.fi`). `drvrescue.fi`: a display driver that took the boot display over and then failed is locked at once and the machine restarts, so a black screen never needs the reset button. Manifest key `bind=manual` (`drvinf.fi`): the package never binds on its own, only `drvctl load <name>` or `retry`. Gate: `tools/bindrescue/run.sh`.

`drvreason.fi` names the package status codes shown in `/proc/drivers`.
- Gates: `drvstore`, `tiers`, `classes`, `devmgr`, `sam`.

`/proc/drivers` shows ` binding=<pkg> ms=<n>` on the `store=` line while a package bind is running; klog source `drvstore` records `bind begin`/`bind end`. A failed store bind adds ` rc=<n>` to its `/proc/drivers` line (X_* in `drvstore.fi`, else the module load/init code) and an L_ERROR klog line `bind failed pci id/rc:` (vendor<<16|device, rc); a refused firmware request logs `drvfw` `firmware request failed code:` (FW_* in `drvfw.fi`). Both survive in the persisted klog. PCI devices that want MMIO are forced to D0 before the module runs.

- `msi.fi`: single-vector MSI programming (`arm`, `retarget` to the calling CPU), used by `drv/blk/ahci_irq.fi` (vector 41) and `drv/gpu/intel/igvbl.fi` (vector 40).
- `pcipm.fi`: boot-time PCIe power management (ASPM L1 + LTR per root/downstream port link, D3hot for allow-listed unclaimed
  Intel devices). Called from `init/stage_bus.fi` after the driver report, shown in `/proc/pcie` (`aspm=`, `d3hot=`),
  opt-out boot word `noaspm`. Gate: `tools/pcipm/run.sh`.
- `pcil1ss.fi`: default on, opt-out boot word `nopcil1ss`: PCIe L1.1/L1.2 power substates on the links `pcipm.fi` put into ASPM L1 (plan from `lib/pcie/l1ss.fi`, read-back check, `l1ss` lines in `/proc/pcie`). Gates: `tools/pcil1ss/run.sh` (plan), `tools/pcipm/run.sh` section 4.

Package install and fallback: `drvctl install` (`kernel/user/drvinstall.fi`) stages the package in `/lib/drivers/.new-<name>`, byte-compares every copied file, asks the kernel to run its boot-time checks on the staged dir (`verify <name>` on `/dev/drvctl`, `drvstore.verify_staged`), then swaps it in and keeps the replaced one as `.prev-<name>`. Dot directories are never scanned as packages. If an installed package fails the scan at boot and `.prev-<name>` is valid, `drvstore` binds the previous one (klog/serial `falling back to previous package <name>`; `/proc/drivers` line `pkg <name> fallback-to-previous <code> <reason>`). Refused packages with no fallback show `pkg <dir> rejected <code> <reason>`. Tested by `tools/drvstore/atomic.part.sh` (part of the `drvstore` gate).
