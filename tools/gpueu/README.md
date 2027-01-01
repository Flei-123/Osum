# tools/gpueu

Tests of the own Intel driver: compiler `lib/gpu/eu`, command streams `lib/gpu/gfx`, kernel client `lib/gpu/i915`.

On the host (`run.sh`, gate `gpueu`):

- `random.fi`: random programs on a simulated core (`sim.fi`, `alu.fi`, `ports.fi`, `own.fi`, `hazard.fi`) against the evaluator, also with so few
  registers that most values live in the memory of the thread.
- `stages.fi`: what the hardware hands to vertex, pixel and compute threads.
- `samples.fi`: shaders that run per sample: number, bit and place of the sample, inputs there, textures with four samples.
- `widths.fi`: which shaders of the driver get a program for 32 pixels at a time.
- `uniforms.fi`: buffer words pushed or fetched once per thread, divisors known in advance, a variable read while its next value exists.
- `primitives.fi`, `patches.fi`: geometry shaders; control and evaluation shaders. `given.fi` has the vertices that go in, `urb.fi` is the memory
  through which the stages hand on their results.
- `between.fi`: one draw with tessellation and a geometry shader, whose commands `jobs.sh` has explained.
- `storage.fi`: arrays in registers and in memory, texture answers that find no register.
- `cases.fi`: compiles and runs one small program for those above; `pushes.fi` hands the pushed words to a thread.
- `encode.sh`, `listing.sh`: the machine code against Mesa's assembler and disassembler.
- `shader.sh <9|12> <8|16|32> <file.spv>`: shows the machine code of a shader; no test, for a look at what the compiler makes of it.
- `jobs.sh`: whole draw and compute jobs through Mesa's command decoder.

On a device with an Intel GPU (build, `tools/qa/hw_walk/push.py`, run; exit 2 = no GPU):

- `device.fi`: random programs as compute shaders, bit for bit against the evaluator.
- `triangles.fi` (`scene.fi`, `paintshaders.fi`): random triangles in every way a draw knows, every pixel computed again.
- `tiles.fi`: images in tiles against the address bits of the manual.
- `precision.fi`: approximated functions against the limits of the Vulkan specification.

The Mesa parts need the reference build of `tools/gpuref` and are skipped without it.
