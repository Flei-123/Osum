# kernel/user/wasmhost

Lean standalone OrientOS WebAssembly application host (no browser UI).

## Purpose

Runs WebAssembly applications built with `firnc --target=wasm32-browser` in a native OrientOS window using the
existing Certus WASM runtime (`/root/certus-ui/lib/wasm/`: validator, x86-64 AOT compiler, W^X code pages,
fuel/breath interruption, and 4 GiB + 2 GiB guard linear memory).

## Modules

- `wh_main.fi` — Entry point, bundle/manifest loader, font loading, interactive window loop, headless test/PPM mode.
- `wh_cli.fi` — CLI flag parsing, structured logging, clock/sleep helpers, and OrientOS key-name mapping.
- `wh_manifest.fi` — Strict capability manifest (`manifest=2` INFO) parser, policy enforcement, and path-jail validator.
- `wh_aotcache.fi` — Hash-checked on-disk x86-64 AOT cache (`OWAC0001`, host helper fingerprint + `.wasm` & payload SHA-256).
- `wh_sha256.fi` — Pure-Firn SHA-256 for AOT cache and integrity verification.
- `wh_storage.fi` — Isolated per-app key-value storage jailed to `<data_dir>/kv/`.
- `wh_sig.fi` — Shared WASM signature builder and byte-slice matcher.
- `wh_gl.fi` / `wh_gl_draw.fi` / `wh_gl_imports.fi` — `firn_gl_*` WebGL2-to-OrientOS GPU/fUi rasterizer bridge.
- `wh_imports.fi` / `wh_dispatch.fi` — `firn.*` and `env.firn_web_*` host imports, capability gates, memory cap, fuel limit, export dispatch, and PPM capture.
- `wh_win.fi` — Thin OrientOS native window adapter (`host` window/canvas/events/DPI scale/dark theme/clipboard).
- `build.sh` — Stages `/root/certus-ui/lib/wasm/`, Certus `rt`/`std`, OrientOS `host`, and `wasmhost/*.fi` into `wasmhost.elf`.

## Build & Gates

    /root/jarvis/bin/heavy bash kernel/user/wasmhost/build.sh [out.elf]
    /root/jarvis/bin/heavy bash tools/wasmhost/run.sh
