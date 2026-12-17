# lib/startsearch

Pure, host-testable core of the start menu search (used by `kernel/user/launcher/`).

- `calc.fi`: expression calculator (recursive descent, no eval); `evaluate`. `calcfmt.fi`: `format` of the result.
- `rowkey.fi`: the one sort key shared by all providers (tier, kind, recent use).
- `provider.fi`: the `Provider` struct every search source implements (rows, plus kind and actions for the detail panel).
- `merge.fi`: asks the registered providers and merges their hits into ONE sorted list (stable, capped at 64 rows).
- `busrows.fi` / `busreply.fi`: state machine and reply parser of the providers that answer over the action bus (`search=bus:<prefix>`); the clock is passed in, the launcher transport is `kernel/user/launcher/lnbus.fi`.
- `indexline.fi`: parser of one line of an app's `search=index:` file.

Protocol and manifest key: `docs/SEARCH-PROVIDERS.md`. Test: `bash tools/startsearch/run.sh`.
