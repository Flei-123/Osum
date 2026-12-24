# tools/sdk

The app SDK host tool `osdk` (docs/SDK.md, docs/manifest-v2.md, docs/APP-DEV-QUICKSTART.md).

- `osdk.py` — entry point: `new`, `check`, `manifest`, `migrate`, `build`, `run`, `publish`, `perms`.
- `manifest.py` — manifest v2 lint and normalisation; `migrate.py` — older INFO files to v2; `storeindex.py` — store index fields.
- `wasmapp.py` — wasm projects (`new --kind wasm`): browser preview with reload (`run --web`), build to a bundle + dev-signed `.opk`,
  app ABI check against Firn's `tools/wasm/app_abi_imports.txt`, publish draft. Needs a Firn checkout (`FIRN_REPO` or `--firn`).
- `template/` — project templates (`main-app|gui|service|wasm.fi.in`, `INFO.in`, symbols).
- `run.sh`, `gui.sh` — gates (`bash tools/sdk/run.sh`; wasm section 2b uses the pinned Firn, `tools/lib/firnweb.sh`).
