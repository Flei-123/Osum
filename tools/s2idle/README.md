# s2idle gate

`run.sh`: suspend-to-idle in QEMU with firmware that has no `_S3` (`-global PIIX4_PM.disable_s3=1`) and an SSDT
(`asl/lps0.asl`, compiled `lps0.aml`) with a lid and a `PNP0D80` LPS0 device whose `_DSM` writes `M<fn>`/`I<fn>` to
the debugcon port 0x402. Three cycles: RTC alarm, power button (`system_powerdown`), key (`sendkey`).
Checks: mode selection, wake causes, D3 in/out, other core parked and back, LPS0 call order.
Counter-proofs: `s2nod3` (no D3), `s2nowake` (events ignored -> safety timeout), firmware with S3 keeps mode `s3`; case 9: the 30 s safety cap ends a sleep nobody wakes, `s2hold` lifts it (power button still wakes).
Device trial: `tools/qa/hw_walk/s0ix_trial.py`.
Surface cases: `asl/pepd.asl` (LPS0 only in `_CID`, like the Surface Laptop 4 PEPD `INT33A1`), `-machine i8042=off`
(port 0x64 reads 0xFF: no phantom key wake), the real SL4 tables from `tools/acpi/real/surface-laptop-4` (`_S3` only
inside `If (SS3)` with `SS3 = 0` -> mode `s2idle`; the PEPD `INT33A1` is found as LPS0 device).

`lid.sh`: 10 cycles lid close -> suspend-to-idle -> lid open through the product path (fake lid `tools/acpiev/asl/laptop.asl`
closed by `powerd inject`, powerd `lid_bat=sleep`, window server standby, `sleepmode.suspend`). The host opens the
lid through the QEMU gdbstub (physical memory write to 0x9F00); QEMU raises no SCI for it, so the test word `s2poll`
keeps a slow tick during the sleep. Second boot: `nos2idle` -> standby only turns the screen off.
Third boot: the real SL4 tables (`tools/acpi/real/surface-laptop-4`, ASLB set through `tools/touchhp/nvs.py`) -> `_LID`
must evaluate (`/proc/sleep` lid_errors 0, lid_aml_error 0); regression gate for SystemMemory regions above the mapped
RAM and for regions whose base is a field (`amlev.region_bind`).

Not covered: real Surface firmware (lid GPE `_L4B` SCI, SAM keyboard as wake source), SLP_S0 residency (only package
C-state MSRs are read, QEMU has none), network after the wake beyond one DHCP lease and three pings.
