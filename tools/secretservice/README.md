# tools/secretservice

Gates of the Secret Service for Linux apps (design: `docs/vault/vaultd.md`, section 8c).

- `origin.sh` (gate `foreignorigin`): the kernel labels every Linux program; vaultd, vaultctl, ptrace and friends refuse it.
- `qemu.sh` (gate `secretservice`): secret-tool, an Electron app and a hostile D-Bus client against `/bin/secretd`.
- `prep.sh <workdir>`: guest root for `qemu.sh`; reuse it with `SECRETSERVICE_WD=<workdir>`.
- `guest/`: `probe.c` (raw kernel bus, static), `attacker.c` (GDBus), `electron/`, `session.sh` (native sh) with
  `wait.sh`, `check.sh` and `logs.sh` (busybox).

Both need `/root/jarvis/bin/heavy`; `prep.sh` needs network for Debian packages and VSCodium.
