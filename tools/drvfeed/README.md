# tools/drvfeed — Driver-Store Feed Builder & Gate

Tools for building `.drv` driver bundles, signing driver feeds (`drivers.tsv` + `drivers.tsv.sig`), and running end-to-end QEMU feed verification.

- `bundle.py` — packs/lists `.drv` driver archives.
- `mkfeed.py` — builds and Ed25519-signs a `drivers.tsv` catalog from package directories.
- `tools/thc/build.sh` — compiles `module/store/intelthc.fi` (+ `lib/thc`), validates `driver.inf` + signature, and packs `drv-intelthc-*.drv`.
- `publish-drivers.sh` — stages and verifies the driver feed (`--dry` verifies without touching `/srv/store/osum/drivers/`).
- `run.sh` — QEMU gate testing HTTPS feed fetch, catalog/bundle/firmware verification, live bind, Intel THC synthetic touch delivery through `k_input_touch`, and missing-right counter-proof.
