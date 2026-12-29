# lib/gpu/eu

Compiler from the shader language (`lib/gpu/ir`) to machine code for the shader cores ("EU") of Intel GPUs: Gen9 (Skylake to Comet
Lake) and Gen12.0 (Tiger Lake, Rocket Lake, Alder Lake). No memory, no kernel calls: a program goes in, bytes and a list of what the
driver has to set up (`gen.Shader`) come out. Entry: `compile.fi`. Users: `lib/gpu/gfx`, `lib/vulkan/intel`.

| file | job |
|---|---|
| `compile.fi` | the passes in order: simplify, lower, registers, code, waits, encoding |
| `gen.fi` | state of the code generator, `Shader`, helpers |
| `lower.fi` | rewrites only this hardware needs |
| `arith.fi` `flow.fi` `memory.fi` `texture.fi` | instructions by topic |
| `vertex.fi` `pixel.fi` `compute.fi` | how a thread starts and ends per stage |
| `slots.fi` | numbers of shader inputs and outputs |
| `inst.fi` `enc.fi` | instruction list, 128 bit encoding of both generations |
| `swsb.fi` | Gen12: what every instruction has to wait for |

## Rules

- Eight lanes per thread. Registers: what the hardware fills, arrays, values up to g91, constants, scratch, results, messages from g112.
- No spilling: a program that needs more registers is refused (`E_REGISTERS`) and the caller draws on the CPU.
- One color target so far.
- The cores treat denormals as zero in arithmetic, round `FMAD` once and only approximate sin, cos, exp2, log2, sqrt and division.
  The evaluator can do the same (`Env.gpu_floats`).

Tests: `tools/gpueu` (gate `gpueu`).
