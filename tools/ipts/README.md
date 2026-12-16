# tools/ipts — gate for the IPTS heatmap / contact library

- `run.sh` — gate `ipts` (summary line `IPTS: N passed, M failed`), host only.
- `host.sh` — builds `oracle.fi` against `lib/ipts`, runs `oracle.py`, compares the finger flag constants with
  `kernel/bus/drvinput.fi`, runs mutants (a sed change in one `lib/ipts` file must make the oracle fail).
- `oracle.fi` — Firn driver: `R` reset, `M <hex>` metadata, `H <hex>` heatmap -> grid hash, `F <hex>` heatmap -> contacts -> slots.
- `model.py` — independent Python model (report encoding, decode, detection, tracking) written from the spec in `lib/ipts/README.md`.
- `oracle.py` — synthetic heatmaps (idle, raised idle level, 1/2/5 fingers, adjacent fingers, palm, edges, flicker, lift,
  parser variants); every oracle answer must equal the model's line, plus checks on what a finger should do.

Library: `lib/ipts`. The QEMU sim of the module (`tools/thc/vm.sh`) feeds the same decoder through the real kernel input path.
