# kernel/user/ota

Parts of the `ota` program (`kernel/user/ota.fi`): feed commands (`otacmd`), shared state (`otabase`),
command dispatcher (`otaapply`, parts in `apply/`), loader/ESP handling (`otaloader`, `espspace`),
trial rollback log (`otatrial`), direct appends to `/var/log/ota.log` (`otalog`: why a trial start was not healthy), overlay apps/roots (`otaapps`, `otaroot`), `/etc/osversion` refresh (`osversion`).

Gates: `ota`, `osupdate`, `feedlisting`, `abkernel`, `pstatscan` (task-table scans cover all 512 slots) (see `tools/qa/gates.tsv`).
