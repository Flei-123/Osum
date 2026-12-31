# tools/module — signed kernel modules (.omod) and the module key policy

Purpose: build and sign `.omod` files, build the signed revocation list, and generate the
trusted-key policy compiled into every kernel (`lib/modpolicy/policydata.fi`).

## Entry points
- `build.sh <out.omod> --source <file.fi> [--seed FILE]` — compile one module and sign it (`mkomod.py build`; extra options go to it, e.g. `--flip-sig`).
- `mkomod.py` — `.omod` container + Ed25519 signature; `show` prints a file.
- `mksperre.py` — signed `/lib/omod.sperre` revocation list.
- `resign.py <out> <package>...` — re-signs driver packages with the release key (see rollout below).
- `pkgsig.py` — checks the signatures of a driver package against a `keys.*` file (`resign.py`, `tools/ota/driver_packages.py`).
- `mkpolicy.py <out> --profile release|transition|test` — trusted keys (`keys.<profile>`) + `banfloor.txt` -> policy. Release refuses keys from `keys.revoked`. Called by `tools/build-kernel.sh` (`--key-profile`).
- `signkey.py seed dev|release | default-seed | pub <seed>` — where the private seeds live.

## Keys (r1423, rotated 10.12.2026)
- Private seeds are never in the repo (`*.seed` is git-ignored). They live in `OSUM_KEY_DIR`
  (default `/root/jarvis/secrets/osum`, mode 600): `release.seed` and `dev.seed` (the old, published dev key).
- Signing tools default to `OSUM_MODULE_SEED`, else `dev.seed`. Release images/feeds set it to `release.seed`.
- `keys.release` = release key only (generated into a lib copy by `tools/lib/keyprofile.sh`). `keys.test` = dev + release
  (the checked-in policy: gates, testmode allowed).
  `keys.transition` = dev + old delivery + release, no testmode (device rollout step, see below).

## Device rollout after the rotation
Devices running a kernel from before the rotation trust only the dev and old delivery keys, so a release kernel
rejects their dev-signed driver packages. One update carries both halves:
1. Get every driver package installed on the devices (a directory per package, as in `/lib/drivers/<name>`).
2. `python3 tools/module/resign.py <driver-dir> <package>... --seed <release.seed>` checks each package against the
   keys of `keys.transition` and writes the re-signed copy into `<driver-dir>/<name>/`.
3. Publish the `release` kernel with those packages (`FEED_DRIVERS=<driver-dir> bash tools/ota/feed-dev.sh ...`, the one
   way driver packages travel, see `kernel/user/ota/apply/`): the old device renews the packages it has, accepts the
   update (feed signing is a separate key), and after the confirmed trial boot only the release key loads.
   A rolled back trial restores the old kernel together with the old packages. Packages that feed-dev builds itself are
   signed with `release.seed`. `tools/ota/publish_system.py` refuses a package the kernel of the stand would not load
   (`--module-keys`, default `keys.release`).
A package left out is rejected afterwards; `--key-profile transition` (dev + old delivery + release)
is the fallback when the installed packages of a device are unknown.

## Tests
- Gate `drvpolicy` (`tools/drvpolicy/run.sh`): key files, no tracked seed, release kernel rejects an
  old-seed module and accepts a release-signed one, testmode=1 ignored on release, honoured on test.
- `OSU_SECS=30 bash tools/osupdate/run.sh` (`tools/osupdate/sec_keyrotate.sh`): old device -> real update -> only the
  release key is trusted.
- Gates `module`, `drvstore`, `drvtest`, `testmark`, `fonts` sign with the dev seed under the test profile.
