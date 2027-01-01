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
- `stbuild`: detail grid, `open_scroll` (the scroll pane every list/grid/updates page lives in; no pages), compat and updates.
- `stdview`: detail view and geometry.
- `stmain`: ask dialogs, batch, grid movement, open detail, quick action.
- `stview`: tiles/list mode and list sort order, kept in `/etc/settings.db` (`store.view`, `store.sort`, `store.sort.desc`).
- `stsort`: orders `s_vis` for the list view (name, category, size; stable).
- `stviewkeys`: clicks on the view buttons and sort header.
- `stviewbuild`: filter bar with the two view buttons, sort header, list rows (the tile fills the whole row card; the Installed tab adds "App info" and "Uninstall" buttons).
- `stctx`: right-click menu of a row or card (open/install/update, app info, uninstall); key range `K_TILE + n` names the row.
- `stviewpaint`: paint callbacks of those tiles (`UD_*` user-data ranges, dispatched in `stchips.tile_cb`).
- `stbadge`: level and runtime format badges; `stcatlabel`: category text. Text with ellipsis or wrapping: `kernel/user/textfit.fi`.

The list view is the default (`store.view`); lists scroll in pane slot `stbase.LIST_PANE`, per-item keys live in ranges of `stbase.MAXI` keys.
Which tab a program lands in: `lib/store/sysclass.in_system_tab` (shell parts only) and `lib/store/registry.kind_tab`.

Gates: `store`, `storetitle`, `storeoffline`, `storetabs` (tab placement), `storelist` (list view geometry at scale 1/1.5/2).
