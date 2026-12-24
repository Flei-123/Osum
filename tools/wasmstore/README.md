# wasmstore: a WASM package on a real guest

`/root/jarvis/bin/heavy bash tools/wasmstore/run.sh`, gate `wasmstore`. The app is built with the pinned Firn (`tools/lib/firnweb.sh`).
The app is `pakete/wasm/tally`; the source is signed with a key made for the run, never the store key.

| File | Job |
|---|---|
| `run.sh` | headless: `opk install`, start through `<bundle>/start`, reboot, remove; without wasmhost the install is refused |
| `window.sh` | sourced by `run.sh`: the Store window installs, opens ("Öffnen") and removes it, German and dark |

`WASMSTORE_HEADLESS_ONLY=1` skips the window, `WASMSTORE_SHOTS=<dir>` keeps its pictures,
`WASMSTORE_KERNEL=<img>` reuses a built kernel.
