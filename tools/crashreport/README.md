# tools/crashreport — gate for the automatic crash report upload

`/root/jarvis/bin/heavy bash tools/crashreport/run.sh` (gate `crashreport`, tier full, needs qemu).
`CRASHREPORT_KERNEL=<k.mb>` reuses a kernel, `CRASHREPORT_OUT=<dir>` keeps the serial logs.

Starts `tools/crashsrv/crashsrv.py` on 127.0.0.1 and boots NVMe images under QEMU user networking
(guest reaches the collector at 10.0.2.2):

- A: `krach kern` panic writes `/var/crash/<sec>.txt`; the next boot runs `crashd --once` and the collector stores
  one signature (kind panic, device hash, report body, no token/password/secret); a further pass sends nothing.
- B: no consent (`auto=false`, or no `auto=` line because nobody was asked) -> `crashd: disabled`, nothing arrives.
- C: boot without network -> `crashd: failed`, report stays queued; next boot with network delivers it, same signature.

Covers `kernel/app/crashd*`, `kernel/app/fetch.fi` (`-p` POST) and `tools/crashsrv/`.
