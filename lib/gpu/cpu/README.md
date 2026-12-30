# lib/gpu/cpu

The processor as a GPU: draws triangles into colour, depth and stencil attachments. Shaders and the fixed pipeline state are linked
into ONE pixel program (`lib/gpu/ir`) that is compiled to machine code. Used by `lib/vulkan` (`vkrender.fi`, `vkvariant.fi`).

| file | job |
|---|---|
| `state.fi` | what a pixel program depends on: attachment formats, depth, stencil, blending |
| `words.fi` | what `setup.fi`, `raster.fi` and `surface.fi` hand to a pixel program, and where |
| `link.fi` | shader + state -> pixel program: coverage, interpolation, tests, texture reads, output |
| `depthstencil.fi` `blend.fi` | the parts of that program for tests and colour output |
| `texture/` | texture reads as part of a program, for all kinds of shaders: `lower.fi` is the entry, `read.fi` one read, `write.fi` one write or atomic change, `unit.fi` what a program looks up at run time, `axis.fi` `cube.fi` `level.fi` `texel.fi` its steps |
| `exec.fi` | optimizes and compiles a program, runs it (reference evaluator without AVX2) |
| `workgroup.fi` | runs the workgroups of a compute shader, also with barriers and shared memory |
| `fiber.fi` | a function that can stop in the middle, for barriers |
| `clip.fi` | clips a triangle against the view volume |
| `setup.fi` | clipped triangle -> edge functions in fixed point and plane equations |
| `raster.fi` | rows of 4x2 pixel blocks -> one program run per row |
| `surface.fi` | attachments as blocks; blocks across the edge of the picture go through a copy |

## Rules

- Everything known when the pipeline is bound is a constant in the program, never a branch per pixel. New state belongs into
  `state.fi`, and `vkvariant.fi` must compare it.
- A pixel centre exactly on an edge belongs to one triangle only (top-left rule, `setup.bias`).
- A pixel with four samples (`setup.Spots`): every sample has its own edges, depth and pixels, the colors are those of the middle. One run of the
  program tests and stores all four and runs the shader once. Only a shader that reads which sample it is for runs once per sample
  (`vkvariant.per_sample`). Both ways calculate the depth alike, because passes that compare for equal depths may mix them.
- Two threads may draw at the same time only when their rectangles share no 4x2 block.
- Speed needs `--opt-level=release-fast`; the default checks every overflow.

Tests: `tools/gpucpu/run.sh` (gate `gpucpu`), pictures against lavapipe: `tools/vulkan/run.sh` (gate `vulkan`), speed: `tools/vulkan/bench.sh`.
