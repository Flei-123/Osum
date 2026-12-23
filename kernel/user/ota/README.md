# kernel/user/ota

Parts of the `ota` program (`kernel/user/ota.fi`): feed commands (`otacmd`), shared state (`otabase`),
command dispatcher (`otaapply`, parts in `apply/`), loader/ESP handling (`otaloader`, `espspace`),
trial rollback log (`otatrial`), direct appends to `/var/log/ota.log` (`otalog`: why a trial start was not healthy; `verdict` also ends the apply log that `ota system status` shows with the trial outcome), overlay apps/roots (`otaapps`, `otaroot`), `/etc/osversion` refresh (`osversion`).

Gates: `ota`, `osupdate`, `loaderupdate`, `feedlisting`, `abkernel`, `pstatscan` (task-table scans cover all 512 slots) (see `tools/qa/gates.tsv`).

Resilience: `otacmd.hole` (every download) retries transport failures and cut bodies with doubling pauses (2/4/8/8/8 s, five stalls in a row end it; a retry that added bytes refills the budget) and resumes a partial file by Range; gate `ota` section (c4) (`tools/ota/server.py --drop-handshakes N --abort-times N`).
Trial start: `oakernel.trial_never_tried` keeps a staged update when the loader never tried slot B (see docs/AB-KERNEL.md, 11.12.2026); `otaloader.offer` stages the shipped loader when the installed one skipped the trial.
Loader updates: `otaloader` (rules), `espfile` (the only write path for loader files), `espmount`, `apply/oaloader` (when); contract with osboot in `lib/osboot`; gate `loaderupdate`.
`/system/sys.stand` phases: `available`, `downloaded`, `applying`, `applied`, `staged` (restart required), `trial` (new kernel runs on probation; written by `oakernel.su_finish` at the trial boot, `commit=` filled from the pending note), `current`, `failed` (+ `reason=`). Settings (`setupdate`, `settingsd.do_sys_status`) and the update tray map these words; `/system/ota.stand` (apps) also gets `reason=` on `failed`.
