# hwsnap

Offline diagnostic snapshot for machines without network.

Run in a terminal of the live system: `sh /bin/hwsnap` (takes about 25 s).

Writes `/var/jarvis/hwsnap.txt` (copy at `/esp/hwsnap.txt`, an OFS directory, not the FAT partition): version, cmdline, hwid, cpus, clock, meminfo, stat, interrupts, schedstat, sysmon, thermal, battery, pci, pcie, usb, usbsum, inputdevs, inputdiag, touchev, hiddesc, hotkeys, acpi (HID list, SCI counters), drivers, net, pressure, softirqs, lspci, ps (twice, 20 s apart), klog.

Prints a digest to the screen (xHCI state, i2c controllers, PS/2 and I2C input counters, SCI storm counters, AMD and i2c-hid ACPI IDs). Photograph the digest.

The stick root is OFS: the full file is readable later over the bridge or from another OrientOS machine, not from Windows.

## I2C touchpad block (AMD and Intel)

`/proc/inputdevs` (section `inputdevs` in the file) lists, one line each:
- `i2c_ctrls= i2c_devs= i2c_aml= hid_devs=` head line.
- `amdN node= hid= uid= sta= base= irq= mmio= comp= hcnt= lcnt= src= ps0=`: every ACPI-enumerated DesignWare controller (AMDI0010, AMDI0510, AMD0010, AMDI0019, INT33C2/3, INT3432/3, 80860F41) with its `_CRS` base and IRQ. `comp=0x44570140` means the register file answered and the controller is used; any other value (0xffffffff, 0x0) means the address is not a DesignWare block; `sta=0x00` means firmware disabled it; `mmio=0x00000000` means it was not mapped. `src=aml` timing from `FMCN`, `calc` computed for a 150 MHz clock, `def` driver default.
- `ps0=` is the outcome of the controller's `_PS0`: 0 none, 1 ran, 256+N failed with AML error N (`amlns` ERR_*: 5 opcode, 8 type, 9 name not found, 10 region, 11 divide by zero). A controller whose `comp=0xffffffff` while `ps0` is not 1 is still power-gated.
- `gpio seen= unmapped= edge=` and `gpioN ctrl= adr= pin= flags= reg= lvl= st= skips=`: the touchpad's GpioInt (AMDI0030, pinctrl-amd registers). `seen=0` means the touchpad `_CRS` has no GpioInt; `unmapped>0` means the GPIO controller named by its ResourceSource has no `_CRS` base (or the pin is out of range); `edge>0` means an edge-triggered pin (not sampled, plain polling). `flags` bit0 = level, bit1 = active low; `reg` is the pad register as firmware left it (bit 16 = level now, bit 23 = output enable); `lvl` the current pin level (0 = asserted for an active-low line); `st=1` means the line was found unreliable (data arrived while it looked idle) and the poll no longer waits for it; `skips` counts bus reads saved. The line is only sampled, no interrupt vector is routed.
- `aml_ini sb= osys_pre= osys_post= tpsa= thha= tple= sdm0= memmiss= memwin= reg= regfail=`: AML state of the touchpad scan. `none` = name missing or evaluation failed (it used to print as `0xffff`); `reg`/`regfail` count the `_REG(space, 1)` calls made first (`kernel/acpi/amlreg.fi`).
- `amlN <path> ini= sta= crs= ...` per HID-I2C candidate and, right below, `aml_traceN lost= <path>=<value> <path>()`: the variables (`path=value`, `obj` = not an integer) and methods (`path()`) that candidate's `_STA` read. All `_STA` values 0 plus a trace naming the flag explains why no touchpad appears.
- `forced=1` on an `amlN` line: no PNP0C50 node answered `_STA` as present (AMD CPU only), so the scan read the `_CRS` of the absent nodes anyway and probed their bus addresses; a part that is really absent only NACKs. The ThinkBook 15 G4 reports all eight nodes with `sta=0x0000`; if `forced=1` lines show `adr=`/`ctrl=` and a device appears, `_STA` was misjudged. `dps0=` is the node's own `_PS0` outcome (0 none or not attempted, 1 ran, 256+N failed with AML error N; same codes as the controller `ps0=`).
- `ctrlN bdf= id= mmio= state= timeout= abort= probes=`: registered controllers (`bdf=0xac00NN` = ACPI-enumerated AMD record NN, `id=0x1022....` AMD vendor).
- `devN ctrl= adr= kind= slot= vid= pid= state= via=`: touchpads/touch screens found; `candN`: PCI candidates that were checked.
- `i2chid: aml n=... cand=... ctrl=... adr=... hreg=...` in the klog section: touchpad candidates from the namespace; `ctrl=0xff` means its I2cSerialBus ResourceSource did not resolve to a registered controller.

The digest prints these lines (`inputdevs: amd`, `ctrl`, `dev`, `cand`, `i2chid: aml`) plus the AMD/ELAN/SYNA/PNP0C50 ACPI IDs: one photo of the screen is enough to tell whether the touchpad controller exists, where it is mapped, and which slave address and HID register the firmware names.

## LAN chip

The klog section holds `r8169: chip xid=0x... fam=...` for Realtek PCIe NICs (10ec:8168 / 8125 / 8136 ...): `xid` is the MAC generation read from TxConfig (Linux `mac_version` table), `fam` one of 8169, 8168-old, 8168G, 8168H, 8168EP, 8125A, 8125B, 8125D, 8126, 8101, unknown. 8168G/H/EP additionally get ASPM and CLKREQ switched off, the PHY woken and Linux' RxConfig. `[NET/WLAN]` in the digest shows the PCI ids; `unknown` with a 0x8168 id means the XID is not in the table yet: photograph that line.
