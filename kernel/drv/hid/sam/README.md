# SAM (Surface Aggregator) driver

Keyboard, touchpad and battery of Surface Laptops sit behind the embedded controller (EC). It speaks the SSH
serial protocol (`lib/ssam/`) over an Intel LPSS UART at 4 Mbaud with RTS/CTS.

| file | job |
|---|---|
| `sam.fi` | stage, bring-up sequence, HID-over-SAM devices, `/proc/inputdiag` getters |
| `samacpi.fi` | AML lookup: `MSHW0084` device, its UART resource, baud, hidden-mode NVS fields |
| `samlpss.fi` | find the UART function (CF8, ECAM, ACPI shadow config), power it, LPSS private reset/remap |
| `samuart.fi` | 16550 register access, LPSS clock M/N candidates, RX/TX |
| `sambat.fi` | battery state machine (STA, BIX, BST, PSRC) |
| `samtmp.fi` | thermal sensor state machine (TMP: sensor mask, temperatures) feeding `acpi/thermsam.fi` -> `sam sensor=` lines in `/proc/thermal`; UNVERIFIED on a device |
| `samsum.fi` | the two diagnostic lines `sam.sum` and `sam.acpi` |
| `samlog.fi` | klog records |
| `samdrv.fi` | driver registry row `sam-uart` (bound when the link is up, failed when the EC is silent) so the device manager and `/proc/drivers` show the UART's state |

## How the UART is found on the Surface Laptop 4 (DSDT/SSDT in `tools/acpi/real/surface-laptop-4/`)

- SSDT5 `\_SB.SSH` (`MSHW0084`): `_CRS` holds `UartSerialBusV2` (hardware flow control, resource source
  `\_SB.PC00.UA00`), `PSBR = 0x3D0900` is the baud (4 Mbaud) that `_INI` writes into the resource. Linux
  (`surface_aggregator/core.c`) takes baud and flow control from that resource.
- DSDT `UA00` has only `_ADR 0x001E0000`: PCI device 00:1E.0. The Intel SerialIo NVS fields `UM00` (mode: 0 off,
  1 PCI, 2/3 ACPI = hidden from PCI, 4 COM) and `UC00` (physical address of the UART's config space) live in the
  platform NVS region `PNVA`.
- In hidden mode 00:1E.0 reads `0xFFFFFFFF` through CF8 and ECAM. The DSDT itself (`URSC.UARB`, `UARH`, `UPS0`) reads
  BAR0 at `UC00 + 0x10` and clears the power state at `UC00 + 0x84`. `samlpss.try_acpi` does the same, `samacpi`
  reads `UM0n`/`UC0n` for the `UA0n` named in the resource source.
- The UART is then used like Linux `intel-lpss` does: private registers at BAR0 + 0x200 (resets 0 then 7, remap
  address, clock M/N with update bit), parent clock 100 MHz, divisor 1, 16x oversampling: 4 Mbaud = 64 MHz = M16/N25.
  M/N are computed from the baud (`samuart.candidate_m/n`), candidates vary parent clock and flow control and
  end with 3 Mbaud.
- After the firmware version request Linux sends display-on (SAM TC 0x01, CID 0x16). `_DSM` function 8
  (`d3_closes_handle`) is 0 on this machine, so no D0-entry request. Without display-on the EC may withhold events.
- HID SET_FEATURE (touchpad modes) has no response (Linux sends it with flags 0): `ssamlink.command` completes on the
  ACK. Waiting for a response cost 1.5 s of boot per mode.
- At poweroff `sam.shutdown` (via `inputclass.shutdown_all`, called from `pwr/poweroff.fi`) sends display-off (CID 0x15) like Linux `ssam_serial_hub_shutdown`; D0-exit is skipped for the same reason as D0-entry.

## Diagnostics

`/proc/inputdiag` ends the SAM block with one `sam.dev.<iid> slot= state= step= vid= pid= rdlen= kind= reports= parse= retry=` line per HID instance (state 1 ok, 2 failed; step = failing stage, 1 HID descriptor, 2 attributes, 3 report descriptor, 4 parse, 5 event enable, 6 descriptor too big). A failed instance is retried up to 3 times, 3 s apart, from the poll tick.

`/proc/inputdiag` (and the `input:` boot lines, and `sh /bin/hwsnap` under `[SAM/BAT/LID]`):

- `sam.sum state=<off|no-acpi|disabled|no-uart|no-ec|up|hid> via=<pci|ecam|acpi|no-func|no-bar|no-map> mmio=<BAR0 physical> clk=<private clock reg> baud= cand= msr= tx= rx= drop= fw= disp= frames= hid=`
- `sam.acpi look=<ok|no-namespace|no-ssh|no-crs|no-uart-res|no-cfg> uart=<UA00> mode=<UM00> cfg=<UC00> id=<config id>`

Reading: `no-uart` + `no-func` = nothing found in PCI and ACPI; `no-ec` with `drop>0` = UART never became ready
(clock/power); `no-ec` with `drop=0 rx=0` = EC silent (flow control, `msr` bit 0x10 is CTS); `up` with `hid=0` =
link fine, no HID reports (`disp=` must be 1).

Tests: `tools/sam/run.sh` (fake EC on a QEMU PCI serial, plus `tools/sam/hidden.sh` with the real SL4 tables and a
fake hidden-mode NVS), gate `sam`.
