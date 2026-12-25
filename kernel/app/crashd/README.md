# kernel/app/crashd — automatic crash report upload

`crashd` (entry `kernel/app/crashd.fi`, installed as `/bin/crashd`, started by `/etc/inittab`
line `crashd:*:respawn:/bin/crashd`; built into `init` for devices whose inittab is older) uploads crash reports the
kernel already writes, after the user agreed:

- kernel panic: `/var/crash/<sec>.txt` (directly, or rescued from the RAM crash band on the next boot)
- hang / NMI watchdog: `/var/crash/<sec>-hang.txt`
- program killed by a fault: `/var/crash/<sec>.txt` at once

Every 60 s (first pass 30 s after start) it lists `/var/crash/[0-9]*.txt` that are not in
`/var/crash/.crashd.sent`, builds a payload and runs `/bin/fetch -p <payload> <url>`.
Failed uploads stay queued; the wait doubles up to 1 h and drops back to 60 s after a clean pass.
`crashd --once` = one pass, prints `crashd: sent|failed <name>` / `crashd: disabled`.

| Module | Job |
|---|---|
| `crashconf.fi` | `/etc/crashd.conf`: `auto=` (settings key `privacy.crashreports`); only `auto=true` sends, a missing file or key means nobody agreed, `url=` (default `https://store.fleitec.com/crash`) |
| `crashqueue.fi` | pending reports, sent log |
| `crashpack.fi` | payload `osum-crash 1`: device (SHA-256 of DMI/NVMe serials, 32 hex), model, build (the report's `version:` line), kind, file, then the report with lines holding token/pass/secret/key=/psk/ssid/@ dropped, body capped at 32 KiB |
| `crashsend.fi` | outbox file + `fetch -p` (exit 0 only on HTTP 2xx) |
| `crashtext.fi` | small byte/line helpers |

Consent: the welcome window asks once (`kernel/user/welcome_crash.fi`: a page of the first-start wizard, or a window of
its own on a device set up earlier). The yes is confirmed in the trusted dialog and stored as `auto=true`; anything else
sends nothing. Later: Settings > System, key `privacy.crashreports`, or `privacy auto crash on|off`.
Collector: `tools/crashsrv/`. Gates: `tools/crashreport/run.sh`, `tools/welcome/consent.sh`.
