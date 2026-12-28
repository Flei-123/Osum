# Apps via Store, system via OTA (r1687)

## Split
- **OTA (image)**: kernel, compositor/window manager, taskbar/shell, fUi runtime, the store itself, `opk`, `ota`.
- **Fixed programs** of the delivered image: desktop, Settings, File Explorer, Terminal, Store, Certus. Besides them
  only system tools stay visible (installer, device manager, task manager, recycle bin, vault). Every other program is
  left out of the delivered (public/universal) image and comes from the Store; gate images still carry all of them.
- **One list**: `tools/pkginv/plan.tsv` decides what the image keeps, what the Store updates and what the gate
  `stdapps` allows. Devices that already have a program keep it: a system update never deletes files.
- **Missing program**: opening a file whose program is not installed asks to fetch it from the Store
  (`kernel/user/handler.fi`, `msgbox --get <app>`).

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
   uninstall button (explorer, settings).

## Publishing
`bash tools/store/publish-bundles.sh [--dry] [--force] [<app> ...]` builds every app of the plan (ELF from
`tools/sync/build.sh`, symbol, recipe) and packages the ones whose content changed: `build=` in the signed package meta is
sha256(ELF + INFO + symbol) (`tools/store/bundlelib.sh`), compared with the live package. The package version is the INFO
`version=` plus the commit count (`1.0.0.8924`), so every change is strictly newer than the last and nobody bumps INFO by hand
(the old rule "package version == image INFO version" left Settings stale on the Surface).
The INFO file inside the package carries the same release version (`stamp_info`): the kernel replaces an image bundle only when
the packaged INFO `version=` is strictly newer than the image's, so a package with the unchanged INFO (1.0.0 = image) was
installed in the plan but never shown (Surface 17.12.: Settings stayed on the image build). `check-bundles.sh` fails then.
Real publishes need a clean checkout.

**Release rule**: `tools/ota/publish-dev.sh` runs `publish-bundles.sh` right after the system feed is verified and then
`check-bundles.sh`, which fails the release unless every preinstalled app's live package has `build=` equal to the build of
`HEAD` (and the INDEX version equals the package version). Gate `tools/storebundles/run.sh` covers the check with
counter-proofs. Devices pick the packages up through `stored` autoupdate (below), ~3 min after every boot.

**Owner of shared files**: a file belongs to exactly one side. Programs and bundle files (`/bin/<app>`, `/apps/<app>.osp/*`)
of a preinstalled app: the Store. Shared data the apps read (`/etc/settings.schema`, `/etc/actions.d/*`, locale files,
fonts/icons): the system image/OTA overlay, never a package, because a package would diverge from what other apps expect.
Consequence for a change that touches both (new setting key + Settings page): the schema must stay readable by the
older app (additive keys only), since the system update and the store update arrive minutes apart.

**One program, two names**: `/bin/<program>` and `/apps/<app>.osp/start` are the same file. When a package takes over a
bundle (or gives it back), `opk` points `/bin/<program>` at the new `start` (`kernel/user/opk/opkimage.fi`,
`point_program`), so a caller of the `/bin` name never gets the older image copy. Gate: `tools/explorerpkg/run.sh`.

## System update leaves Store apps alone
Rule: the system feed (`system/<channel>`, overlay + `syslink` + `sysapp`) changes system parts only. An app of
`tools/pkginv/plan.tsv` is changed only by the Store; a system update never overwrites a newer Store version.
- **One list**: `tools/pkginv/plan.tsv`. `bash tools/store/gen-storelist.sh` writes `lib/store/storelist.fi`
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

## ABI guard for Store packages
A package built for a newer kernel than the running one must not replace a working app (same rule as `sysapp`,
`docs/APP-UPDATES.md`).
- **Manifest**: meta key `abi=<N>` (additive extra field, inside the hashed + signed meta; old clients ignore it).
  `tools/store/publish-bundles.sh` stamps every package with the app ABI of the build stand
  (`tools/store/kernel-abi.sh` reads `APP_ABI` in `kernel/lib/version.fi`, the value `version.app_abi()` returns).
  Missing field = ABI 1. Driver packages keep their own module `abi` and are not gated.
- **Device** (`kernel/user/opk/opkabi.fi`, called from `opkpkg.abi_ok`): `opk install` and `opk update` read the kernel ABI
  (` abi N` in `/proc/version`, no field = 1). Package ABI > kernel ABI -> refused with
  `opk: needs a system update, abi N (this system: M): <name>`, exit code 5, the installed version stays active.
  `stored` (manual update and the `autointervall` round) runs the same `opk update`, so both paths are covered.
- **Marker**: a refusal writes `/system/abiblock/<name>` (`<version> TAB <kernel abi>`). It counts only for exactly that
  feed version on that kernel ABI, so a system update (higher ABI) or a newer package makes it stale on its own.
  `opk catalog` adds column 7 (`1` = installed, newer package refused for its ABI); the auto-update round skips such
  apps instead of downloading the package every 6 h.
- **Store window**: `store.list` reports the state word `system`; the window shows no Update button but the text
  `store.needsys` ("Needs a system update" / "Braucht ein System-Update") in the detail view and as the status chip;
  the installed version can still be opened and removed.
- **Gate**: `tools/storeabi/run.sh` (abi = kernel + 1 refused by install and update, abi = kernel installed, missing field
  installed as ABI 1, catalog flag).

## Open
- The feed `INDEX` has no ABI column (the host `opk.py` accepts only 5/6 columns), so the Store learns about a blocked
  package after the first refused attempt (auto-update runs ~180 s after start), not before the download.
- Packages not built by `publish-bundles.sh` (Certus, Linux, xremote) carry no `abi=` yet and count as ABI 1.
