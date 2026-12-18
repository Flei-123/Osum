# tools/hwfeat

Gate `hwfeat` for the automatic hardware feature ladder (`kernel/diag/feat`, `lib/hwfeat`, `docs/HWFEATURES.md`).

- `oracle.fi`: host oracle for `lib/hwfeat` (state transitions, journal damage: every flipped byte and every truncation is rejected).
- `journal.py`: independent Python encoder/decoder of the journal; the gate compares its bytes with the Firn encoder and uses it to seed journal files into QEMU images.
- `host.sh`: oracle, cross check and source mutants (each must turn the oracle red).
- `vm.sh`, `cases.sh`: QEMU cases. One QEMU process reboots by itself (watchdog reset, `crashrestart`, `reboot`), so the CMOS store survives between boots of a case.
  Cases: probe panics -> strike -> ban in boot 3; probe hangs -> TCO watchdog -> strike -> ban; confirmed feature stays on; control without failure; clean reboot is no strike; journal restored / damaged / half / foreign / `.bak`; "try again" request; mutated library (no strikes) must not ban.
- `run.sh [host|all]`: `/root/jarvis/bin/heavy bash tools/hwfeat/run.sh` (about 8 minutes, builds a mutant kernel). `KERNEL=<osum.mb>` reuses a kernel, `HWFEAT_KEEP=<dir>` keeps the serial logs.
