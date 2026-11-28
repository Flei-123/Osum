# PACKAGE — one package format, one update channel (L2 PKG-ONE, 28.11.2026)

Decision (Boss): ONE format for apps, drivers, system and themes; ONE signed index per channel; old formats are converted, then removed.

## 1. Inventory (state before L2)

| # | Format | Where it lives | Reader / writer |
|---|---|---|---|
| 1 | `.opk` container `OPKG0001` (header 64 B, `key=value` meta, payload archive) | store feed `INDEX` + `<name>-<n>.opk` + `.sig` | write `kernel/user/opkpack.fi:502`, install `kernel/user/opk.fi` (`packet_check`, `cmd_installieren`), show `kernel/user/opkinspect.fi:172`, host `tools/lib/opkpfad.py` -> `opk.py` |
| 2 | `.osp` bundle directory in `/apps` (`INFO`, `start.txt`, icons, optional `STORE_ONLY`, `SYSTEM`) | image `assets/apps/*.osp`, linked from `/store/<hash>` | `opk.fi` `apps_build`, `name_is_bundle`, `bundle_is_image`; `kernel/user/appforget.fi`; `tools/k15/bundle.py` |
| 3 | driver package: `driver.inf` + `driver.inf.sig` + `<module>.omod` in `/lib/drivers/<name>/` | `docs/DRIVER-STORE.md`, `tools/drvstore/mkpkg.py` | kernel `kernel/bus/drvstore.fi` (`scan_one:376`, `scan:583`), `kernel/user/drvpkg.fi:427 install_dir`, `kernel/user/drvctl.fi:271 cmd_install`, `:352 cmd_remove`, feed client `kernel/user/drvfeed.fi` |
| 4 | OTA feed parts: `LISTING` (`OTA3`), `sysfile kernel|file|roots|notes`, `sysgz`, `sysapp`, `package` lines, `VERZEICHNIS` | `/srv/store/osum/aktuell`, `/srv/store/osum/system/dev`, `/srv/store/osum-dell` | client `kernel/user/ota/otaapply.fi:444` (`sysfile`), `:446` (`sysgz`), `kernel/user/ota/otaapps.fi:15` (`sysapp`), trial `kernel/user/ota/otatrial.fi`; publish `tools/ota/publish.py`, `publish_system.py`, `publish_app.py` |
| 5 | catalog `apps.tsv` (+ `.sig`), `index.json`, `entry.json` | `/srv/store` | client `kernel/user/stored.fi:34-35`; publish `tools/store/publish-certus.sh:79`, `tools/ota/publish.py:136`, server tool `/root/orientstore/werkzeug` (own git repo, 32 files) |

Publish scripts today: `tools/ota/{publish,publish-dev,publish-hp,publish-system,republish-hp,feed-dev}.sh` (6), `tools/store/{publish-app,publish-certus}.sh` (2), plus `tools/ota/pakete.sh`/`standpkg.sh`/`xrstand.sh`, and the Python publishers above.

Two feeds today: store feed (`INDEX`, 6 columns `name version sha256 size file arch`) and OTA feed (`LISTING`, `package/system/sysfile` lines, `revision` register).

## 2. Target format

The container stays `OPKG0001` (header, meta, payload archive, Ed25519 `.sig` over the whole file). Everything else is added without breaking existing packages:

- Meta key `type=app|driver|system|theme`. Absent means `app`. Unknown value: refused at build and at install.
- Install target per type (`tools/pkg/manifest.py install_target`):
  - `app` -> `/apps/<name>.osp` (today's path through `/store/<hash>` and the generation PLAN)
  - `driver` -> `/lib/drivers/<name>` (payload = `driver.inf`, `driver.inf.sig`, module file; meta `module`, `abi`, `rank`)
  - `system` -> `/system/overlay` (payload = `bin/*`, `boot/osum.mb`, `etc/*`; meta `abi`; swapped with the existing journal + trial)
  - `theme` -> `/etc/themes/<name>`
- Registry and install database: one PLAN per generation (`/system/generations/<n>/PLAN`, `opk.fi`), content store `/store/<hash>`. Uninstall = new generation without the package, `toepfe` pots removed, `appforget.forget` for pins/use/taskbar, payload unreachable and collectable.
- One signed `INDEX` per channel. Columns: `name version sha256 size file arch type` (7th column is additive; old clients read 6).
- Channels are indexes, not directory families: `stable`, `dev`, `hp`, `dell` (`tools/pkg/manifest.py CHANNELS`).
- Signature: Ed25519, same key as today (`/system/schluessel.pub`). Trial/rollback (`otatrial.fi`) and additive publishing stay: a published number is never reused, nothing is deleted from a feed.

Host tool `tools/pkg/` (no dependency on `/root/orientstore`):

| Command | Does |
|---|---|
| `pkg.py keygen <seed>` | new 32-byte Ed25519 seed, prints the public key |
| `pkg.py convert bundle <dir.osp>` | `.osp` directory -> `type=app` package |
| `pkg.py convert driver <dir>` | `driver.inf` directory -> `type=driver` package |
| `pkg.py convert system <stand>` | OTA stand (`LISTING` `sysfile` lines, hash-checked) -> one `type=system` package `system-base` |
| `pkg.py index <feed>` | writes the signed `INDEX` over all `*.opk` |
| `pkg.py verify <feed>` | index signature, package hashes, package signatures, type vs index, manifest rules |
| `pkg.py show <pkg>` | type, install target, file list |

Manifest rules (`tools/pkg/manifest.py`): name `[a-z0-9][a-z0-9._-]{0,62}`, not reserved (`account app arch kernel pref setting source`), `version` set, `type` known; driver needs `driver.inf`, `driver.inf.sig` and its `module` file; system needs numeric `abi` and files only under `bin/ boot/ etc/`; theme needs files.

## 3. Stages

1. DONE (this branch): format + type field, `opktype.fi` (refuses unknown types at build and install, refuses `driver|system|theme` at install until routed, `opk show` prints type), `tools/pkg/` converter/index/verify, gates `tools/pkgone/run.sh` (host) and `tools/pkgone/guest.sh` (QEMU).
2. PARTLY DONE (driver routing): `opk install` routes `type=driver` through `kernel/user/opkdriver.fi` into `/lib/drivers/<name>` (`drvpkg.install_dir`, no generation PLAN entry; remove with `drvctl remove`), `drvctl install <pkg.opk>` runs `/bin/opk install` (`kernel/user/drvopk.fi`). OPEN: `drvfeed.fi` still reads `drivers.tsv` bundles instead of the unified INDEX. Original plan: route `type=driver` in `opk.fi` to `/lib/drivers/<name>` (call `drvpkg.install_dir`), `drvctl install <pkg.opk>`, `drvfeed.fi` reads the unified index. Gates: drvstore 89/0, classes.
3. System on opk: `otaapply.fi` consumes `type=system` packages from the index; `LISTING` `sysfile/sysgz/sysapp` lines become package entries; trial/rollback unchanged. Gates: ota --kurz 177/0, osupdate.
4. PARTLY DONE (`tools/pkg/publish`, gate `tools/pkgone/publish.sh`): `pkg.py publish <dir> --channel stable|dev|hp|dell --root <root> --seed <seed> [--apply]` (dry run default, additive, backup under `<root>/.backup`, verify after write, auto restore on failure) and `pkg.py rollback`. OPEN: remove old formats and the 8 old publish scripts; the server tool `/root/orientstore/werkzeug` moves into the repo or is named as external. Publishing to the live `/srv/store` only here, additive, with backup and a HP/Dell update check.

Not touched: `/srv/store`, live feeds, signing bundles.
