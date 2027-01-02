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
`bash tools/store/publish-bundles.sh [--dry] [--force] [<app> ...]` builds every app of `preinstalled.txt` (ELF from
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

## System update and Store apps
Rule: **one version rule** (`opkver.is_newer`): only a strictly newer version replaces what is there. It decides the
package/image takeover (`opkimage.supersede`), the Store's update list (`opkcat`, so auto-update never downgrades) and
therefore what a system update ends up showing. The image build stamps the preinstalled bundles with the same release
version their packages get (`tools/store/stamp-bundles.sh`).
- **One list**: `tools/store/preinstalled.txt`. `bash tools/store/gen-storelist.sh` writes `lib/store/storelist.fi`
  (`<app>:<program>` per line, program from the bundle `start.txt`); `--check` fails when it is stale (osupdate gate 29).
- **Device rule** (`kernel/user/ota/apply/oastore.fi`): the update renews the *image copy* of a Store app and never
  writes over a package. Superseded bundle: INFO and program go into `*.image`, links and other members are skipped.
  Package-only bundle: untouched. Missing bundle: the image version is laid.
- **After the update or a rollback**: `stored serve` sees a changed `/etc/osversion` and runs `opk rebuild`, which picks
  the newer of package and image (`stored/stsystem.fi`).
- **sysapp**: `otaapps.plan` skips Store apps with `ota: app is updated by the Store, skipped: <name>`.
  `tools/store/publish-app.sh` refuses them and names `publish-bundles.sh`.
- The rule lives in the updater that applies the update: a device coming from an older system still needs the app
  packages published from the same stand (`publish-dev.sh` does that).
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
