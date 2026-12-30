# lib/gpu/ir/regs

Register allocation for back ends that keep values in registers (`lib/gpu/eu`, `lib/gpu/ir/x86`).

- `shape.fi`: what is known about every `IF` and `LOOP` before code is generated.
- `live.fi`: from where to where a variable holds something that is still read, and whether it must start as zero.
- `alloc.fi`: one register or memory slot per value and variable, for its whole life.

Tests: `tools/gpueu` (gate `gpueu`), `tools/gpuir` (gate `gpuir`).
