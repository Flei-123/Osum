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
| `storage.fi` `texels.fi` | storage images: messages that know the format, packing texels where the hardware does not |
| `interpolator.fi` | inputs at a place the shader names |
| `target.fi` | a pixel shader reads the color that is there |
| `sample.fi` | which sample a pixel shader works on, its place, inputs at that place, single samples of a texture |
| `vertex.fi` `pixel.fi` `compute.fi` | how a thread starts and ends per stage |
| `uniform.fi` | values that all lanes share: flat inputs and buffer words at constant addresses, pushed by the hardware or read once per thread |
| `fill.fi` | the one shader with a message for clears: the same color for sixteen pixels |
| `slots.fi` | numbers of shader inputs and outputs |
| `inst.fi` `enc.fi` | instruction list, 128 bit encoding of both generations |
| `aim.fi` | results computed right where the message wants them |
| `swsb.fi` | Gen12: what every instruction has to wait for |
| `cost.fi` | estimate of the time a thread takes, to choose between numbers of lanes |

## Rules

- Eight lanes per thread; pixel shaders also exist with sixteen and 32 (`Options.lanes`), where a value takes two and four registers.
  Registers: what the hardware fills, arrays, values up to g91, constants, scratch, results, messages from g114.
- No instruction but a branch runs on more than sixteen lanes. With 32 every instruction is written once per half (`gen.enter`), the second half
  first, so that the first one is at hand again afterwards. What the hardware fills, values, flags and the messages to the targets exist once
  per half; scratch and texture messages are shared, one half after the other.
- More lanes only pay when a thread mostly waits. `cost.cycles` estimates that, `gpu.gfx.program` chooses.
- With `Options.pushes` the driver must set up every `Shader.push`; their registers lie between `Shader.payload` and the inputs.
- The components of a texture read arrive in neighbouring registers where there are some (`alloc.group_of`). Reads are started early
  (`gpu.ir.opt.ahead`); when that takes too many registers, `compile()` tries again without.
- No spilling: a program that needs more registers is refused (`E_REGISTERS`). The caller then does without so many
  lanes, or draws on the CPU.
- A pixel shader runs once per pixel or once per sample (`gen.PER_PIXEL`, `gen.PER_SAMPLE`). Per sample there is only one width.
- The cores treat denormals as zero in arithmetic, round `FMAD` once and only approximate sin, cos, exp2, log2, sqrt and division.
  The evaluator can do the same (`Env.gpu_floats`).

Tests: `tools/gpueu` (gate `gpueu`).
