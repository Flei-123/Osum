# tools/wasmhost

QEMU end-to-end gate for OrientOS `wasmhost` (Etappe 1 + Etappe 2):
- Real fUi `.wasm` app (`gallery9.wasm`) rendering in QEMU via `/bin/wasmhost`
- Hash-checked x86-64 AOT disk cache: cold miss -> warm hit -> 1-byte tamper rejection
- `firn_gl_*` GPU bridge (`clear_color`, `clear`, VBO + `draw_arrays_instanced` quad, `read_pixels`)
- Install-time AOT (`--precompile`, `--evict`), cache hit on first start, same PPM as a fresh compile
- Bundle mode: `apprights load` + `/apps/<n>.osp/start` runs confined (sandbox=files); control run proves the kernel, not the host, blocks the write
- Strict capability manifest validation (`manifest=2` INFO)
- Isolated per-app storage + path-escape blocking (`..`, `/etc/passwd`, `a/b`)
- Negative escape tests: disallowed host import (`wasi_snapshot_preview1.path_open`), infinite-loop fuel trap, OOM initial memory & `memory.grow` cap.

## Entry point

`abi.sh` (gate `wasmabi`): ONE app ABI. The same Firn-built `notebook.wasm` runs in the node host (Firn `tools/wasm/apphost.mjs`) and in `/bin/wasmhost` under QEMU with the same `--input=` script; every stage (empty, typed, saved, restart) must give the same frame sha256. Needs a Firn checkout (`FIRN_REPO`, default the main checkout).

    FIRN_REPO=<firn> /root/jarvis/bin/heavy bash tools/wasmhost/abi.sh

`run.sh` (gate `wasmhost`):

    /root/jarvis/bin/heavy bash tools/wasmhost/run.sh
