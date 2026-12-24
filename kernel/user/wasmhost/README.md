# kernel/user/wasmhost

Lean standalone OrientOS WebAssembly application host (no browser UI).

## Purpose

Runs WebAssembly applications built with `firnc --target=wasm32-browser` in a native OrientOS window using the
existing Certus WASM runtime (`/root/certus-ui/lib/wasm/`: validator, x86-64 AOT compiler, W^X code pages,
fuel/breath interruption, and 8 GiB + 64 KiB PROT_NONE guard-region linear memory with SIGSEGV trap handling).

## Modules

- `wh_main.fi` — Entry point, bundle/manifest loader, font loading, interactive window loop, headless test/PPM mode.
- `wh_cli.fi` — CLI flag parsing, structured logging, clock/sleep helpers, and OrientOS key-name mapping.
- `wh_manifest.fi` — Strict capability manifest (`manifest=2` INFO) parser, policy enforcement, and path-jail validator.
- `wh_aotcache.fi` — On-disk x86-64 AOT cache backend for Certus `wcache`/`waot_cache`. Stores `<sha256_32>.aot` via atomic `.tmp` + `fsync` + `rename` and swaps the `current` pointer atomically; preserves the previous entry across one swap for 0-downtime updates and prunes obsolete `.aot`/`.tmp` files on `--cleanup` or the next clean `--precompile`.
- `wh_cpu.fi` — Hash of the exact CPU (leaf 1 model/features, leaf 7, leaf 0x80000001; no APIC id) via `osum_cpuid` in `kernel/user/sysstub.s`.
- `wh_buildid.fi` — Compiler id (SHA-256 prefix over `lib/wasm/*.fi`); committed as a stub, `build.sh` writes the real value into the staged copy.
- `wh_bundle.fi` — Bundle mode paths: `<dir>.osp/{INFO,app.wasm,aot/}`, data in `/data/<id>`, window app id = bundle id.
- `wh_sha256.fi` — Pure-Firn SHA-256 for AOT cache and integrity verification.
- `wh_storage.fi` — Isolated per-app key-value storage jailed to `<data_dir>/kv/`.
- `wh_sig.fi` — Shared WASM signature builder and byte-slice matcher.
- `wh_gl.fi` / `wh_gl_draw.fi` / `wh_gl_imports.fi` — `firn_gl_*` WebGL2-to-OrientOS GPU/fUi rasterizer bridge.
- `wh_imports.fi` / `wh_dispatch.fi` — `firn.*` and `env.firn_web_*` host imports, capability gates, memory cap, fuel limit, export dispatch, and PPM capture.
- `wh_script.fi` — Headless input script (`--input='click:x,y;text:abc;key:Enter;frame'`, one frame after each command; an unknown command fails the run). Same syntax as the node host `apphost.mjs` of the Firn repo, so one script drives both hosts.
- `wh_win.fi` — Thin OrientOS native window adapter (`host` window/canvas/events/DPI scale/dark theme/clipboard).
- `build.sh` — Stages `/root/certus-ui/lib/wasm/`, Certus `rt`/`std`, OrientOS `host`, and `wasmhost/*.fi` into `wasmhost.elf`.

## Native-speed model (Boss decision 15.12.2026)

1. **Install time.** The package manager (`kernel/user/opk/opkwasm.fi`, so the Store and `opk install` alike) runs
   `wasmhost <store>/app.wasm --precompile --cache-dir=<store>/aot` after unpacking: validate, compile for this CPU,
   write `aot/<sha256>.aot`. The `/apps` view links those files; app start loads that code (log `aot cache hit`).
   Other CPU, new compiler or rebuilt host = header mismatch = recompile at start.
   `--evict=<old.wasm>` drops a replaced entry.
2. **Kernel sandbox.** `opk` makes `<bundle>/start` a symlink to `/bin/wasmhost` (packages ship no native code), so the
   kernel labels the process `app:<n>`; INFO `sandbox=files`, `net=`, `perm=` are enforced by the kernel for that
   process (`docs/APP-RECHTE-ENERGIE.md`). The cache is part of the bundle because a confined app may read `/apps/`
   but write only `/data/<n>`. The in-host manifest gate stays as a second layer.
3. **Runtime.** Shared with Certus (`/root/certus-ui/lib/wasm`); no second compiler. Not yet at native speed: see `tools/wasmhost/bench/README.md`.

## Build & Gates

    /root/jarvis/bin/heavy bash kernel/user/wasmhost/build.sh [out.elf]
    /root/jarvis/bin/heavy bash tools/wasmhost/run.sh
    /root/jarvis/bin/heavy bash tools/wasmhost/bench/run.sh [runs]   # native ELF vs wasm, ratio
