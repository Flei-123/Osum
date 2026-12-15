# tools/storeruntime

Tests for OrientStore package runtime format (`wasm`, `native`, `linux`, `wine`) parsing, fallback derivation, and UI badges / detail safety line.

- `run.sh`: host unit tests (`host.fi`), kernel profile compile check (`kcheck.fi`), and mutation counter-probes against `lib/store/runtime.fi`.
- `ui.sh`: QEMU UI verification at 100/150/200% scale, light + dark mode, list + tile + detail views with PNG screenshots.
