# tools/vpclenovo

Gate for the Lenovo `VPC2004` Fn-key device (`kernel/pwr/vpc.fi`) with the REAL ThinkBook 15 G4 ABA (21DL) DSDT from
`tools/acpi/real/lenovo-21dl`: EC query `_Q04` -> `Notify(VPC0, 0x80)` -> `VPCW`/`VPCR` mailbox -> one event per set bit
(camera, mic mute, brightness, touchpad ...).

- Run: `bash tools/vpclenovo/run.sh` (`VPCLENOVO_IMG=<kernel.mb>` skips the build, `VPCLENOVO_KEEP=<dir>` keeps the serial logs).
- Test bed: boot word `ecsim` (software EC, `kernel/acpi/ecio.fi`) plus the mailbox model `kernel/acpi/ecsimfw.fi` and the
  scenario `kernel/acpi/ecsimvpc.fi`.
- Counter-check: boot word `noec` -> no EC driver, `_Q04` never runs, no `vpc:` line.
- Not proven: real EC firmware timing and which bit each physical key raises (device untested).
