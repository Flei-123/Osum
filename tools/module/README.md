# tools/module — signed kernel modules (.omod) and the module key policy

Purpose: build and sign `.omod` files, build the signed revocation list, and generate the
trusted-key policy compiled into every kernel (`lib/modpolicy/policydata.fi`).

## Entry points
- `build.sh <out.omod> --source <file.fi> [--seed FILE]` — compile one module and sign it (`mkomod.py build`; extra options go to it, e.g. `--flip-sig`).
- `mkomod.py` — `.omod` container + Ed25519 signature; `show` prints a file.
- `mksperre.py` — signed `/lib/omod.sperre` revocation list.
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
Devices running a kernel from before the rotation trust only the dev and old delivery keys, so a
release-signed module does not load there, and a release kernel rejects their dev-signed modules.
1. OTA a `transition` kernel (`OSUM_KEY_PROFILE=transition bash tools/ota/feed-dev.sh ...`): old modules keep working.
2. Publish the re-signed (release key) module/driver packages; the transition kernel accepts them.
3. OTA a `release` kernel (default of `feed-dev.sh`); from then on the dev key is dead on that device.

## Tests
- Gate `drvpolicy` (`tools/drvpolicy/run.sh`): key files, no tracked seed, release kernel rejects an
  old-seed module and accepts a release-signed one, testmode=1 ignored on release, honoured on test.
- Gates `module`, `drvstore`, `drvtest`, `testmark`, `fonts` sign with the dev seed under the test profile.
