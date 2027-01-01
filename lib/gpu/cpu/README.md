# lib/gpu/cpu

The processor as a GPU: draws triangles into colour, depth and stencil attachments. Shaders and the fixed pipeline state are linked
into ONE pixel program (`lib/gpu/ir`) that is compiled to machine code. Used by `lib/vulkan` (`vkrender.fi`, `vkvariant.fi`).

| file | job |
|---|---|
| `state.fi` | what a pixel program depends on: attachment formats, depth, stencil, blending |
| `scene.fi` | the draws of a pass: batches become triangles, then tiles get their pixels, both on many threads |
| `team.fi` `seat.fi` | the threads, and what each of them owns |
| `arena.fi` | memory that is given back all at once |
| `bins.fi` | which triangles reach which tile, in the order of the draws |
| `fill.fi` | a rectangle of one color, tile by tile: the clears of a pass |
| `words.fi` | what `setup.fi`, `paint.fi` and `surface.fi` hand to a pixel program, and where |
| `link.fi` | shader + state -> pixel program: coverage, interpolation, tests, texture reads, output |
| `linkstate.fi` `linktests.fi` `linkcolors.fi` | its parts: what all of them know, depth and stencil, colors |
| `depthstencil.fi` `blend.fi` | the parts of that program for tests and colour output |
| `texture/` | texture reads as part of a program, for all kinds of shaders: `lower.fi` is the entry, `read.fi` one read, `write.fi` one write or atomic change, `unit.fi` what a program looks up at run time, `axis.fi` `cube.fi` `level.fi` `texel.fi` its steps |
| `exec.fi` | optimizes and compiles a program, runs it (reference evaluator without AVX2) |
| `workgroup.fi` | runs the workgroups of a compute shader, also with barriers and shared memory |
| `fiber.fi` | a function that can stop in the middle, for barriers |
| `primitives.fi` | points, lines and triangles -> clipped triangles in the lists of their tiles |
| `clip.fi` | clips a triangle against the view volume |
| `setup.fi` | clipped triangle -> edge functions in fixed point and plane equations |
| `raster.fi` | a pixel program with all it draws with, and one triangle ready for it |
| `paint.fi` | the part of a triangle inside of a tile: rows of 4x2 pixel blocks -> runs of the program |
| `surface.fi` | attachments as programs see them, in place; blocks across the edge of the picture go through a copy |

## Rules

- Everything known when the pipeline is bound is a constant in the program, never a branch per pixel. New state belongs into
  `state.fi`, and `vkvariant.fi` must compare it.
- A pixel centre exactly on an edge belongs to one triangle only (top-left rule, `setup.top_left`).
- A pixel with four samples (`setup.Spots`): every sample has its own edges, depth and pixels, the colors are those of the middle. One run of the
  program tests and stores all four and runs the shader once. Only a shader that reads which sample it is for runs once per sample
  (`vkvariant.per_sample`). Both ways calculate the depth alike, because passes that compare for equal depths may mix them.
- Nothing about the threads may change a pixel: a tile belongs to one thread, which draws its triangles in the order of the draws, and all
  positions are relative to the triangle, never to the tile. `OSUM_VULKAN_THREADS` sets the number of threads.
- Draws whose programs write to memory run alone and on one thread, their order counts.
- A pixel program exists up to three times (`link.ANYTHING`, `SOLID`, `SOLID_EVEN`): the last two leave out what is certain in covered blocks
  and without perspective. `vkvariant.fi` builds them once a pipeline has drawn enough such blocks. They must draw exactly the same.
- Structs are passed as pointers where it happens per triangle or per row: by value means a copy.
- Speed needs `--opt-level=release-fast`; the default checks every overflow.

Tests: `tools/gpucpu/run.sh` (gate `gpucpu`), pictures against lavapipe: `tools/vulkan/run.sh` (gate `vulkan`), speed: `tools/vulkan/bench.sh`.
