# lib/store

Pure, dependency-free store classification and planning logic shared by `kernel/user/stored`, `kernel/user/store`, `kernel/user/storecat2`, and host tests.

- `registry.fi`: app kind (`app`/`system`/`runtime`/`cli`), tab routing, dependency planning.
- `storeapps.fi`: Store-owned app <-> `/bin` program, over the generated table `storelist.fi` (used by `ota` and `opk`).
- `sysclass.fi`: system/essential/featured/hidden app classification.
- `runtime.fi`: package runtime format (`wasm`/`native`/`linux`/`wine`) parsing and fallback derivation from variant/platform/name.

Gates: `tools/storetabs/run.sh`, `tools/storeruntime/run.sh`.
