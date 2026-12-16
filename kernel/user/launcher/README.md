# kernel/user/launcher

The start menu program (`/bin/launcher`). `kernel/user/launcher.fi` is the facade: imports, the export block
and `u_start` (the event loop); everything else lives here as modules without an export block (cross
references are `module.name`, cyclic imports are fine).

- `lnstate`: constants, all shared state and string buffers.
- `lndebug`: serial debug log helpers.
- `lnfind`: search, rebuilds the result list for the typed term.
- `lnlaunch`: start an entry, open store hits/settings, close the menu.
- `lnpins`, `lnctx`, `lnmru`: pinned tiles, tile context menu, recently started programmes.
- `lnhome`, `lntiles`, `lnbest`, `lnw11cb`, `lnbuild`: home view layout, tile/list lines, best match, cards, scene construction.
- `lnconf`: configuration, style and app list refresh.
- `lngeom`: anchor, size, refit, head follow.
- `lnpower`: power button popup and actions.
- `lnrects`: rectangle/node dumps for the audit.

Gates mutate the sources by exact text (qualified names): `startrecent` (`lnmru.mru_load`), `startnav`
(`lntiles.home_arrow`), `searchrank` (`lnfind.fi`, `launcher.fi`), `k15` (noname check over `srcview`).
Other gates: `startsmall`, `startctx`, `startheads`, `powermenu`, `pinaudit`, `startfresh`.
