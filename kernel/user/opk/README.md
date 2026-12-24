# kernel/user/opk

Package manager (`/bin/opk`). `kernel/user/opk.fi` keeps the export block and `u_start`; the rest lives here.
Siblings `opkver`, `opkpack`, `opkdriver`, `opkrecipe`, `opkinspect`, `opkinit`, `opkio`, `opksign`, `opktype` stay in `kernel/user/`.

- `opkbase`: shared constants and statics.
- `opkfile`: file read/write, commit, current-generation paths.
- `opkarch`: archive unpack, bundle detection, bus reload.
- `opkpkg`: signature/packet checks, package write.
- `opkdepver`: dependency tokens, installed version.
- `opkdepbase`: shared state.
- `opkcmd`: install/remove/generation/list commands.
- `opkcat`: update and catalog commands, index parsing.
- `opkabi`: ABI guard: package `abi=` vs kernel ABI, refusal marker for the Store (`docs/APP-STORE-SPLIT.md`).
- `opkwasm`: WASM packages (`app.wasm`; the `start` symlink needs OFS v3): refuse without `/bin/wasmhost` (exit 5), precompile into the store directory,
  `start` symlink to the host in the `/apps` view. One path for install, update, rollback and repair.
- `opkimage`: store updates for image (SYSTEM) bundles: supersede by a newer package, restore, installed state (`docs/APP-STORE-SPLIT.md`).

Gates: `shipcheck`, `store`, `appinfo`, `ota`, `appskeep`, `explorerpkg`, `storeabi`.
