# kernel/user/store

App store (`/bin/store`). `kernel/user/store.fi` keeps the export block, `u_start` and `main`; the rest lives here.
Siblings `storetabs`, `stored`, `storeicon`, `storecat2`, `storeapps`, `storeautostart`, `storegeom`, `storelocal` stay in `kernel/user/`.

- `stbase`: shared constants and statics.
- `stcat`: catalog/text helpers.
- `stlist`: list loading (bus and local fallback), filtering.
- `stchips`: chips, cards, skeletons.
- `stplan`: navigation plan, buttons, titles, job state.
- `stverb`: bus verbs (`call_verb`, `load_status`, auto-update switch).
- `stnavbase`: shared job-name buffer.
- `stbuild`: detail grid, pager, compat and updates.
- `stdview`: detail view and geometry.
- `stmain`: ask dialogs, batch, grid movement, open detail.

Gates: `store`, `storetitle`, `storeoffline`.
