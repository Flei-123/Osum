# kernel/user/ota

Parts of the `ota` program (`kernel/user/ota.fi`): feed commands (`otacmd`), shared state (`otabase`),
command dispatcher (`otaapply`, parts in `apply/`), loader/ESP handling (`otaloader`, `espspace`),
trial rollback log (`otatrial`), overlay apps/roots (`otaapps`, `otaroot`), `/etc/osversion` refresh (`osversion`).

Gates: `ota`, `osupdate`, `feedlisting`, `abkernel` (see `tools/qa/gates.tsv`).
