# lib/gpu/ir

Shader intermediate language of the own graphics stack (roadmap group "Eigener Grafik-Stack"). Front ends (SPIR-V, later GLSL)
produce it, back ends (CPU machine code, Intel EU) consume it. No vendor knowledge in here.

| file | job |
|---|---|
| `op.fi` | opcodes and their type signatures |
| `prog.fi` | program container and builder |
| `verify.fi` | all rules below; must pass before a program runs |
| `scalar.fi` | exact result bits of every arithmetic instruction (shared by evaluator and constant folding) |
| `atomic.fi` | one lane of `ATOMIC`, for evaluator and machine code |
| `eval.fi` | reference evaluator, 8 lanes; back ends are compared with it |
| `opt/` | passes that simplify a program; `opt/optimize.fi` runs them. `unroll.fi` writes loops out whose trips are known, `flatten.fi` turns short branches into choices, `ahead.fi` starts texture reads early |
| `x86/` | machine code for AVX2 with FMA: `compile.fi` is the entry, `gen.fi` places of values, `arith.fi` `memory.fi` `pixels.fi` `flow.fi` `span.fi` the instructions, `enc.fi` `ins.fi` their bytes |
| `regs/` | from where to where a value or variable is needed, and the register it gets |
| `fuzz/` | random programs for the tests |

## Rules

- Everything is scalar and 32 bits wide: `F` float, `I` integer, `B` condition. Front ends split vectors.
- A value is the index of its instruction and is assigned once. It is visible in its own block and the blocks inside.
- Data that crosses blocks (SPIR-V phi, loop counters) goes through variables: `VGET` / `VSET`. Indexed data: `AGET` / `ASET`.
- Control flow is nested, never a jump: `IF [ELSE] ENDIF`, `LOOP body CONTINUING step ENDLOOP`, with `BREAK`, `CONT`, `KILL`, `RET`.
  `ENDLOOP` goes back while any lane still runs. GPUs and masked SIMD both need this form.
- Out-of-range buffer, shared and array accesses read 0 and swallow writes. Integer division by zero: quotient all ones, remainder =
  dividend. Shift counts use the low 5 bits. `FMAD` rounds once. A GPU may
  drop denormals (`scalar.arith_gpu`, `Env.gpu_floats`).
- `FSIN FCOS FEXP2 FLOG2 FATAN2` are correct to the last bits only here; back ends may differ within the Vulkan limits.
- `DDX` / `DDY` are only defined where all four lanes of the quad run. Pixel shaders therefore run whole quads and the caller
  discards the helper lanes.
- Variables and arrays start at zero.
- `SPAN` (at most once, outermost level) turns a program into a loop over `Env.blocks` pixel blocks of 4x2 pixels: what stands in front
  of it runs once and may only compute, the rest runs per block with fresh variables. All eight lanes run at the start of a block. `BLOCK` is the number of its
  first pixel, `LDPIX` / `STPIX` read and write one word of its pixels (1, 2, 4, 8 or 16 bytes) in place. `Env.surfaces` holds the address of
  the upper and of the lower row for each surface; lanes that are not running keep their pixel.
- `LDINAT` reads an input as it is somewhere else in the pixel. `cpu/link.fi` turns it into arithmetic, so the evaluator and the backends never see it.
- `LDTARGET` reads the color that is there at this pixel, which takes one run per sample. `cpu/linkcolors.fi` turns it into `LDPIX`.
- `PACKB` holds four numbers in 0..255 and puts them together as bytes. Only programs for the CPU use it.
- `TEX` returns red; the three `TEXC` after it are green, blue, alpha. `STTEX` writes a texel; the two `TEXC` after it carry red and green,
  blue and alpha.
- `ATOMIC` reads a word of a buffer or of shared memory, stores a new one and returns the old one, lane after lane. `ATTEX` does it with a
  texel; the `TEXC` after it carries value and expected value.
- At a `BARRIER` the running lanes wait for the rest of their workgroup (`Env.wait`). All invocations must reach the same ones.

Tests: `tools/gpuir/run.sh` (gate `gpuir`).
