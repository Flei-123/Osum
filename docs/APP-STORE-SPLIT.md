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

## System update leaves Store apps alone
Rule: the system feed (`system/<channel>`, overlay + `syslink` + `sysapp`) changes system parts only. An app of
`tools/store/preinstalled.txt` is changed only by the Store; a system update never overwrites a newer Store version.
- **One list**: `tools/store/preinstalled.txt`. `bash tools/store/gen-storelist.sh` writes `lib/store/storelist.fi`
  (`<app>:<program>` per line, program from the bundle `start.txt`); `--check` fails when it is stale (osupdate gate 29).
- **Device rule** (`kernel/user/ota/apply/oastore.fi`): an overlay entry is skipped when it names a file of a Store app
  (`/apps/<app>.osp/...` or `/bin/<program>`) and the bundle `/apps/<app>.osp` exists, as image bundle or as active
  package. Same for `syslink` lines of such a bundle (`oaoverlay.su_ovl_line`, `oafiles.su_link_line`: one filter for
  stage, journal, swap, restore, so the journal never lists a Store file).
- **Fallback**: no bundle at all -> the update lays the image version (offline start of a new app, same as before).
  A fresh image installs the first version; from then on only the Store moves it.
- **sysapp**: `otaapps.plan` skips Store apps with `ota: app is updated by the Store, skipped: <name>`.
  `tools/store/publish-app.sh` refuses them and names `publish-bundles.sh`.
- **No boot-time `opk rebuild` needed**: the update no longer touches the package files, so the package stays active
  after the update (osupdate gate 29 checks INFO version + start hash after the new kernel is confirmed).
- **Store checks live**: `stored serve` runs `stored work autoupdate` once ~180 s after start (min of the interval and 180 s),
  then every `autointervall=` s (default 21600 = 6 h) in `/etc/store.conf`. It installs every installed app with a
  newer signed version, image bundles included (catalog: installed + not current), max 16 per round, unless
  `autoapps=nein` or the app is in `autooff=`. See `docs/STORE-OBERFLAECHE.md`.

## Open
- Store packages carry no ABI field: `app_abi` vs kernel ABI is enforced for `sysapp` only (`docs/APP-UPDATES.md`).
  A Store package built for a newer kernel is not refused and the Store shows no "needs system update" yet.
