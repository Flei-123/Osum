# lib/gpu/ir/regs

Register allocation for back ends that keep values in registers (`lib/gpu/eu`).

- `shape.fi`: what is known about every `IF` and `LOOP` before code is generated.
- `alloc.fi`: one register or memory slot per value and variable, for its whole life.

Tests: `tools/gpueu` (gate `gpueu`).
