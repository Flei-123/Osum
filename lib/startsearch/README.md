# lib/startsearch

Pure, host-testable core of the start menu search (used by `kernel/user/launcher/`).

- `calc.fi`: expression calculator (recursive descent, no eval); `evaluate` + `format`.
- `rowkey.fi`: the one sort key shared by all providers (tier, kind, recent use).
- `provider.fi`: the `Provider` struct every search source implements.
- `merge.fi`: asks the registered providers and merges their hits into ONE sorted list (stable, capped at 64 rows).
- `indexline.fi`: parser of one line of an app's `search=index:` file.

Protocol and manifest key: `docs/SEARCH-PROVIDERS.md`. Test: `bash tools/startsearch/run.sh`.
