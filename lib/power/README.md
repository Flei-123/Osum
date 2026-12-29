# lib/power

Shared, host-testable power-management helpers used by both the kernel and userland (`powerd`).

- `mwait.fi`: CPUID leaf 5 EDX sub-state parsing and MWAIT hint policy per power profile (`PROF_SAVE`, `PROF_BALANCED`, `PROF_PERF`), called by `kernel/pwr/mwaitcaps.fi` and `kernel/pwr/pwr.fi`.
- `policy.fi`: laptop power policy (`/etc/power.conf`: lid action, screen-off, standby timers, brightness per AC/battery).
- `blstore.fi`: backlight persistence format and settle tracker.
- `lowbatt.fi`: THE low-battery decision (filter, warnings, countdown, shutdown); glue in `kernel/user/batteryguard`.
- `battest.fi`: THE battery time estimator (EMA-smoothed rate, CV-taper charge model, unknown right after a plug change); fed by `kernel/pwr/batt.fi` `feed_estimate`, read through `PG_BATMINUTES`.
- `hibimg.fi`, `standbylayout.fi`: hibernate/standby image layout.

Tests/Gates: `tools/battest/run.sh`, `tools/power/run.sh` (`tools/power/host.fi`), `tools/acpicst/run.sh`, `tools/idlepower/run.sh`.
