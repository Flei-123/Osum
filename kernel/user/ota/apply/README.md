# kernel/user/ota/apply

Implementation of `ota system apply` and the other `ota` commands, split out of `kernel/user/ota/otaapply.fi`
(which keeps only the command dispatcher `u_start`; `kernel/user/ota.fi` calls it).

- `oabase`: shared strings, paths and constants.
- `oaesp`: ESP / loader config handling, pending-apply marker, bridge guard.
- `oaloader`: when the flows stage or confirm a new boot loader (rules in `../otaloader.fi`).
- `oastore`: Store-owned apps (generated `lib/store/storelist.fi`): a system update renews their image copy (parked `*.image` while a package supersedes it) and never writes over a package.
- `oafiles`: path checks, download-to-staging helpers, gunzip, symlink and exec-bit rules.
- `oafetch`: fetch lock, kill/running checks.
- `oadrivers`: the two line kinds of driver lines in the signed list (`driverpkg` package members, `driver` shared firmware); only installed packages are renewed. `otacmd` counts them into `su_nfiles`.
- `oapackages`: fetches a changed package whole and hands it to the installer, which stages it for its trial start; never swapped in place (gate: `osupdate` section 31).
- `oaoverlay`: overlay journal (stage, swap, restore, drop).
- `oarepair`: at an unchanged stand, installed driver files that differ from the signed list are fetched again (a client older than the driver lines skips them); `search` reports, `apply` and the periodic check renew.
- `oakernel`: kernel image fetch, predownload, root apply, auto-check.
- `oaapply`: live apply, trial boot/service commands, apply report.
- `oaguard`: `ota trialguard`, restarts an unconfirmed kernel trial after `guard=` s (spawned by `kernel/init/bootguard.fi`).
- `oasystem`: `ota system search|apply|status` command handlers.

Layering is strictly downward (`oabase` < `oaesp` < `oastore` < `oadrivers` < `oafiles` < `oafetch` < `oapackages` < `oaoverlay` < `oarepair` < `oakernel` < `oaguard` < `oaapply` < `oasystem`).
Pure move: the kernel disassembly equals the pre-split one modulo symbol names.

Gates: `osupdate` (section 31 covers driver packages), `loaderupdate`, `abkernel`, `jsigheal`, `ota` (see `tools/qa/gates.tsv`).
