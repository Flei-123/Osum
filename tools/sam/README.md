# tools/sam

Gate `sam`: the Surface Aggregator driver against fake hardware.

| file | job |
|---|---|
| `run.sh` | entry point: fake EC on a QEMU `pci-serial` (link, descriptors, keyboard/touchpad reports, battery, display-on, display-off at poweroff in order before the S5 write), negative controls (mute EC incl. poweroff without notification, corrupt events, no battery, `nosam`); `SAM_ONLY=hidden` runs only the hidden-UART part |
| `ec.py` | the fake embedded controller (events only flow after the display-on request, like the real sequence; optional third argument = file that gets one `tc= cid=` line per request) |
| `ptp.py` | Windows Precision Touchpad report descriptor (five finger collections, 645 bytes, more than 64 fields) and its touch reports; `ec.py ptp` serves it, `run.sh` asserts parse=0 and touches>0 (red on kernels with 64 fields per descriptor) |
| `hidden.sh` | sourced by `run.sh`: real Surface Laptop 4 ACPI tables replayed, UART not in PCI space, found only through AML (`SAM_BASE_KERNEL=<older kernel>` adds the control that must find nothing) |
| `hidblob.py` | guest memory images for `hidden.sh`: platform NVS with `UM00`/`UC00` and the UART's shadow config space |
| `ovmf.sh`, `sl4-ssdtsurf.dsl` | manual: stick image under OVMF with the real `SsdtSurf` table |

Driver code: `kernel/drv/hid/sam/` (see its README).
