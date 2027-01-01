# tools/linuxapps/lxstore

Store packages of Linux desktop apps (`.opk` plus payload parts, installed by `lxapp`).

- `mkpkgs.py`: musl apps from a prepared Alpine root, listed in `../store-apps.tsv`; holds the shared package format.
  The package name is the apk name; files no apk carries come from an optional hook `../store-extra/<name>.sh`,
  apks that are only loaded at run time (no apk dependency names them) from `../store-extra/<name>.apks`.
- `mkdebpkgs.py`: glibc apps on top of `runtime-glibc-debian13`, listed in `../deb-apps.tsv`.
- `debset.py`: pins and unpacks a Debian package set (`sets/<name>.tsv` and `.lock`).
- `fetchapp.py`: hash-checked download of one upstream `.deb` of the registry.
- `gate/run.sh` (gate `lxdebstore`): install through the store, start, stop and remove in QEMU.
- `gate/wine.sh` (gate `winestore`): the Wine package from a signed test feed, started with an `.exe` and an `.msi`.
  `gate/lib.sh` holds what both store-path gates share.
- `stage_feed.sh`: copies built packages to a feed. Publishing needs the owner's go.
- Gate: `run.sh` (unit tests `test_plan.py`, `test_debpkgs.py`, icon registry).
