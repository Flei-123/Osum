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
- `opkimage`: store updates for image (SYSTEM) bundles: supersede by a newer package, restore, installed state (`docs/APP-STORE-SPLIT.md`).

Gates: `store`, `appinfo`, `ota`, `appskeep`, `explorerpkg`, `storeabi`.
