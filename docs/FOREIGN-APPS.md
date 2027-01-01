# Foreign apps: install like an APK

Goal: an app that is not in the Store (a `.deb`, an AppImage, later a Windows `.exe`) is installed
through ONE path and ends up exactly like a Store app: own package folder, start-menu entry with
icon, file-type associations, uninstall in Settings, same rights rules, a warning for an unsigned
source (Android "unknown sources").

Status (17.12.2026, stage 2a): host converter + gate, the glibc runtime package `runtime-glibc-debian13`,
guest-side unpack libraries (`lib/unpack`) and a QEMU gate with a real galculator .deb are done. The
on-device install dialog is NOT built yet (see "Stage plan"). Nothing here has been run on a real device.

## 1. One install path

```
file (.opk | .deb | .AppImage | .exe | .apk)
  -> detect kind (magic bytes, never the extension alone)
  -> inspect: metadata, icon, rights, runtime needs, conflicts   (plan, nothing written)
  -> install dialog (fuiscene): origin, trust stage, size, rights, runtime, conflicts
  -> convert to a local app package (same layout as Store Linux apps)
  -> install via the normal package path (/apps/<name>.osp, lx.* payload, deps=)
```

| kind | stage | converter | runtime package |
|---|---|---|---|
| `.opk` | native, done | `opk install` | none or `deps=` |
| `.deb` | stage 1 (host done) | `tools/foreignapps` (`fa_deb`) | `runtime-glibc-debian13` |
| AppImage type 2 | stage 1 (host done) | `tools/foreignapps` (`fa_appimage`) | `runtime-glibc-debian13` |
| `.exe` | stage 3 | PE detect, prefix per app | `wine` (Wine 11, an ordinary store app, not a runtime of this table; `docs/WINE-FEASIBILITY.md`) |
| `.apk` (Android) | parked | none | needs an Android runtime, out of scope |

Detection by magic: `!<arch>` = deb, ELF with `AI\x02` at byte 8 = AppImage type 2, `MZ` = PE.
AppImage type 1 (ISO9660) and 32-bit images are refused with a clear message.

## 2. Local package layout

Identical to what `tools/linuxapps/lxstore/mkpkgs.py` builds for Store Linux apps, so `lxapp`,
`lxrun` and `lxuninstall` need no special case. The converter reuses its helpers.

| file | content |
|---|---|
| `start` | the launcher program (same as Store Linux apps) |
| `lx.app` | `exec=`, `proc=`, `check=`, `env=` from the `.desktop` `Exec=`; `needs=<runtime>` per runtime (see below) |
| `lx.manifest` + `*.tar.partNNN` | payload tar, split and hashed |
| `lx.files` | every payload path; uninstall removes exactly these |
| `store.meta` | name, title, summary, category (from `Categories=`), icon, version, `origin=foreign`, `source=`, `trust=` |
| `origin.meta` | source kind, original file name, SHA-256, trust stage, runtimes, rights, installed size |
| `lx.assoc` | `mime=` lines from `MimeType=`; consumed by the file-type registry (`lib/filetype`), not duplicated here |
| `icon.png/svg` | the app's own icon; conversion to an `.osym` symbol is open (until then `icon=run`) |
| recipe `deps=` | runtime packages, resolved by the normal dependency check |

Payload placement:
- `.deb`: files keep their `usr/...` paths inside the Linux root; every path is tracked in `lx.files`;
  a path already owned by another package is a conflict (reported, install blocked).
- AppImage: relocated to `opt/foreign/<name>/` (one folder per app), launched through its `AppRun`.
  Target for debs too once `lxrun` can run an app in an overlay root (stage 2).

Refused at the boundary: `..` paths, devices and fifos in archives, wrong architecture (only
`amd64`/`all`), packages without a `.desktop` entry (nothing to put in the start menu), duplicate
app names. Maintainer scripts (`postinst` ...) are NOT run; the plan warns.

## 3. Shared runtimes instead of per-app libraries

`tools/foreignapps/runtimes.tsv` lists runtime packages and the Debian package names each provides.
`Depends:` groups are resolved against it (alternatives with `|` work, versions are not compared in
stage 1). A group no runtime provides blocks the install: "dependency not provided by any runtime: X".

| runtime | provides | state |
|---|---|---|
| `runtime-glibc-debian13` | libc6, glib, gtk3, pango, cairo, fonts, ... | available (built by `tools/foreignapps/runtime`, 105 pinned Debian 13 packages, about 85 MiB payload) |

`needs=<runtime>` in `lx.app` makes `stored` stage that runtime's payload before the app's (`stage_needs`) and `lxapp start`
refuse with `lx: runtime not installed: <name>` when its marker `/usr/share/lx/<name>.installed` is missing. An app with
`needs=` does not use the musl runtime `linuxrt`; an app without it keeps the old rule.

Until a runtime is `available` the dialog shows it as a warning and `opk` refuses the install through
the normal `deps=` check (missing dependency), so the user sees what is needed instead of a crash.

## 4. Trust stages (like "unknown sources")

| stage | meaning | dialog |
|---|---|---|
| `store` | opk signed by the OTA/Store key | normal install |
| `signed` | opk signed by a key the user trusted | names the signer, one confirmation |
| `unsigned` | everything converted on the device (every `.deb`/AppImage) | red warning, needs the "Install unknown apps" switch (Settings, off by default), SHA-256 shown |

The converted package is always `unsigned` in stage 1: the origin file carries no signature we
verify (a `.deb` has none, AppImage signatures are not checked yet). `origin.meta` keeps the SHA-256
of the original so a later feed or user key can upgrade the stage.

## 5. Rights and sandbox

Foreign apps get the same model as Store apps (`docs/APP-RECHTE-ENERGIE.md`): identity label
`app:<name>` from the bundle path, `perm=` declared in the manifest, granted per right, default deny.
Stage 1 declares NO rights (`rights=` empty in `origin.meta`), so a foreign app gets no network and
no gated rights until the user grants them in App info. Honest limit: file isolation does not exist
for any app yet (S-010), so "same rules" includes that gap.

## 6. Uninstall and updates

- Uninstall: Settings > Apps uses the normal removal; `lx.files` lists every payload path, so nothing stays behind.
- Updates: a foreign app has no update channel. Re-opening a newer `.deb`/AppImage with the same name
  is an update when the SHA-256 differs (stage 2); a feed URL in `origin.meta` is a later option.

## 7. Stage plan

1. Host converter + gate (done): `tools/foreignapps/run.sh`.
2. On device. Done (2a): `runtime-glibc-debian13` package, `needs=` staging, guest-side unpack libraries (`lib/unpack`:
   ar/.deb, squashfs; xz/zstd/gzip come from the Firn toolchain `compress.*`), QEMU gate `tools/foreignapps/qemu/gate.sh`
   with the real galculator .deb. Open (2b): handler entries for `.deb`/`.appimage` in the file-type registry,
   `foreigninst` install dialog (fuiscene), "Install unknown apps" switch, a guest program that runs the conversion
   on the device (the converter is still Python on the host), AppImage QEMU gate, absolute symlinks in debs
   (`std.safefs` refuses them: the converter must rewrite them).
3. `.exe` through `wine`.

### On-device install, current state (31.12.2026)

A double-click on a `.deb` or type 2 AppImage opens `kernel/user/foreigninst.fi` (`etc/handlers.conf`). It asks with
name, origin and size and writes an ordinary app bundle `~/apps/<name>.osp/` (`start` = `#!/bin/lxapp`, `lx.app`,
`INFO`, `origin.meta`, `root/`) for that user only. The start menu lists `~/apps` next to `/apps`, `lxapp` starts it
with the same code as a Store app, and it is removed from the menu's "Uninstall" or by double-clicking the package
again. Set-id files, devices, `..`/absolute paths, escaping links, names taken by `/apps` and packages without a
program are refused.

`lxapp start` runs as the session user for every caller: a root caller prepares the session and then drops to that
user. Per-user files live in `/run/xfx-<uid>/` (created at sign-in): the wayd record, the app's pid and log.

The installer and `lxapp` show their messages through the dialog service (`svcosum`, answered by `dialogd`).
Service files of an ordinary account live in `~/.appdata/<app>/services/` (private to that account), those of the
administrator in `/data/<app>/services/` (`kernel/user/services/svcroot.fi`).

Limits: a `.deb` keeps its files below `root/`, so a program with compiled-in `/usr/share/...` paths does not find its
data (AppImages are relocatable). The runtime `runtime-glibc-debian13` must be installed from the Store; the installer
and a start from the menu say so. Icons are letter tiles, Settings > Apps does not list these bundles.

## 8. Electron apps (VSCodium)

VSCodium 1.143.17232 runs for a normal user in QEMU (gate `tools/vscodium/run.sh`: terminal pty, shell
environment, open folder, edit + save, git), and its `.deb` converts with `runtime-glibc-debian13`. Not shippable
yet: Chromium's sandbox does not start (`tools/vscodium/README.md`), so the test passes `--no-sandbox`; the
converted package has not been installed through a launcher on OrientOS (stage 2b is missing).
