# s2idle gate

`run.sh`: suspend-to-idle in QEMU with firmware that has no `_S3` (`-global PIIX4_PM.disable_s3=1`) and an SSDT
(`asl/lps0.asl`, compiled `lps0.aml`) with a lid and a `PNP0D80` LPS0 device whose `_DSM` writes `M<fn>`/`I<fn>` to
the debugcon port 0x402. Three cycles: RTC alarm, power button (`system_powerdown`), key (`sendkey`).
Checks: mode selection, wake causes, D3 in/out, other core parked and back, LPS0 call order.
Counter-proofs: `s2nod3` (no D3), `s2nowake` (events ignored -> safety timeout), firmware with S3 keeps mode `s3`.
Not covered: real Surface firmware, SLP_S0 residency (only package C-state MSRs are read, QEMU has none), wake
by non-PS/2 keyboards.
