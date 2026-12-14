# Apps via Store, system via OTA (r1687)

## Split
- **OTA (image)**: kernel, compositor/window manager, taskbar/shell, fUi runtime, the store itself, `opk`, `ota`.
- **Store packages**: every app listed in `tools/store/preinstalled.txt` (explorer, calc, settings, snip, viewer).
  The image still ships them as bundles (`/apps/<name>.osp` with a root-owned `SYSTEM` marker) so a fresh
  device works offline; the bundle INFO `version=` is the version the store reports as "installed".

## Rules (implemented)
1. **Installed**: `opk catalog` reports an image bundle without package as installed; it is current unless the
   feed version is higher (`opkimage.image_state`). The Store shows an update button then.
2. **Store update wins**: `opk update <app>` installs the signed package. `opk rebuild` (`opkpkg.apps_build`) first
   restores every parked image file (`opkimage.restore_all`), then lets a package that is strictly newer than the
   bundle INFO `version=` take over `INFO` and `start` (`opkimage.supersede`). The `SYSTEM` marker is never touched,
   so the app keeps its system origin (AB-003); only the signed package content changes.
3. **No rollback by the image**: when the image bundle is the same or newer, the image wins; the package is ignored
   until it is newer again. `opk remove <app>` restores the shipped INFO/start (nothing parked is left).
4. **Not removable**: apps of the essential/optional class in `lib/store/sysclass.fi` carry `s_system` and get no
   uninstall button (explorer, settings, calc, snip, viewer).

## Publishing
`bash tools/store/publish-bundles.sh [--dry] [--force] [<app> ...]` — bump `version=` in `assets/apps/<app>.osp/INFO`,
run the command: it builds the package (ELF from `tools/sync/build.sh`, symbol, recipe), adds it to the catalog
(`store add`) and puts it into the signed feed (`opk-feed-live.sh`). Apps not newer than the live INDEX are skipped.

## Open (not done in r1687)
- **OTA overlay vs parked files**: the OTA overlay (`kernel/user/ota/apply/oaoverlay.fi`) rewrites
  `/apps/<n>.osp/INFO` and the `start` link. While a package is active these names are the package links, so an
  overlay would overwrite the package files and the next `opk rebuild` would put the OLD parked image files back.
  Needed: when `<member>.image` exists the overlay must write to `<member>.image` instead (journal op in `su_ovl_each`).
  Until then run `opk rebuild` after every OTA and re-update from the Store if the image INFO was newer.
- Boot-time `opk rebuild` does not exist; the view is rebuilt on install/remove only.
