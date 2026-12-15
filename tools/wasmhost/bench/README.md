# tools/wasmhost/bench

Native-vs-wasm speed of the same Firn source in one QEMU boot.

- `calcengine.fi` — calculator expression engine (no imports); the shared workload. Proxy for the shipped calculator, which uses
  the OrientOS-only fuiscene API and cannot be built for `wasm32-browser`.
- `calcbench_native.fi` — OrientOS ELF entry, times itself with the monotonic clock.
- `calcbench_wasm.fi` — `wasm32-browser` entry; `wasmhost` logs `start_ms=` around the guest call.
- `run.sh [runs]` — builds both, precompiles the wasm (install step), runs both `runs` times, checks the checksums match, prints medians and the ratio.

Entry: `/root/jarvis/bin/heavy bash tools/wasmhost/bench/run.sh 5`. Part of the wasmhost work (`kernel/user/wasmhost/README.md`).
