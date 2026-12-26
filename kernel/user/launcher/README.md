# kernel/user/launcher

The start menu program (`/bin/launcher`). `kernel/user/launcher.fi` is the facade: imports, the export block
and `u_start` (the event loop); everything else lives here as modules without an export block (cross
references are `module.name`, cyclic imports are fine).

- `lnstate`: constants, all shared state and string buffers.
- `lndebug`: serial debug log helpers.
- `lnfind`: search, asks the providers (via the registry), merges to ONE list, rebuilds the table.
- `lnprov`: THE REGISTRY of search providers (one line per provider, order = tie order). `pv*.fi`: the providers (`pvapps`, `pvsettings`, `pvstore`, `pvfiles`, `pvcalc`, `pvcmd`, `pvinapp`, `pvbus`), each with `fn provider()`; interface in `lib/startsearch/provider.fi`, protocol in `docs/SEARCH-PROVIDERS.md`. `lnbus`: transport of `pvbus` (action bus, no waiting, pumped from the main loop).
- `lndetail`: the detail panel right of the result list (shows the row under the list cursor: icon, title, kind, actions from the provider; `follow` runs every loop pass). `lnact`: texts and default callbacks the providers share for it.
- `lnrows`: merged rows -> text blob, icons, serial log. `lnsrcdecl`: which installed apps declare an INFO `search=` source.
- `lnlaunch`: start an entry, open store hits/settings, close the menu.
- `lnpins`, `lnctx`, `lnmru`: pinned tiles, tile context menu, recently started programmes.
- `lnhome`, `lntiles`, `lnw11cb`, `lnbuild`: home view layout, tile/list lines, cards, scene construction. There is no best-match card: left is the ONE ranked result list, right the detail panel of the selected row.
- `lnconf`: configuration, style and app list refresh.
- `lngeom`: anchor, size, refit, head follow. The menu height follows the reserved work area, not the bar thickness.
- `lnpower`: power button popup and actions.
- `lnrects`: rectangle/node dumps for the audit.

Gates mutate the sources by exact text (qualified names): `startdetail` (`lndetail.follow`), `startrecent` (`lnmru.mru_load`), `startnav`
(`lntiles.home_arrow`), `searchrank` (`pvstore.fi`, `startsettings.fi`), `k15` (noname check over `srcview`).
Host gate `startsearch` (calculator, sort key, registry/merge, launcher compiles). Other gates: `startsmall`, `startctx`, `startheads`, `powermenu`, `pinaudit`, `startfresh`.
