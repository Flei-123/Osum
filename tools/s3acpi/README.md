# s3acpi

Gate for ACPI `_S3_` sleep-package lookup across real firmware tables and the screen-off fallback when S3 is absent.

- Entry: `tools/s3acpi/run.sh [new-kernel.mb] [old-kernel.mb]` (or `tools/qa/gates.sh --only s3acpi --run`).
- Host check (`tools/s3acpi/host.fi`): feeds `lib/power/s3acpi.fi` with the real DSDT/SSDT corpora under `tools/acpi/real/{hp-827d,surface-laptop-4,amd-server}` plus `iasl`-compiled SSDT, prefix, `VarPackageOp`, `\RootPrefix`, `\_SB`, `If`/`Else`, and `Method` cases, followed by mutations.
- QEMU checks: replays `hp-827d`, `surface-laptop-4`, and `amd-server` against the new kernel (and `hp-827d` against a pre-fix counter-proof kernel), then boots the window server with `-global PIIX4_PM.disable_s3=1` and `standby --wish` and expects reply 5 (screen off) plus the `S3 not supported by firmware` log line.
