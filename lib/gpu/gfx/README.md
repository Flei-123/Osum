# lib/gpu/gfx

Command streams for Intel GPUs, Gen9 and Gen12.0: what stands in a job, from the first register to the draw. Users: `lib/vulkan/intel`
and the device tests in `tools/gpueu`.

| file | job |
|---|---|
| `stream.fi` | command buffers and the state block of one job |
| `ring.fi` | buffers that serve one job after the other, as soon as the GPU is through with them |
| `base.fi` | registers, caches, base addresses, switch between draws and compute |
| `surface.fi` | buffers and images (levels, layers, cubes, volumes) as a shader or a target sees them |
| `tile.fi` | how images lie in memory, copies between tiles and rows |
| `sampler.fi` | how a texture is read: filters, wrap modes, levels, comparison |
| `program.fi` | compiled shaders in GPU memory; `Set` = the shaders of a draw |
| `compute.fi` | runs a compute shader |
| `draw/pen.fi` | entry for draws; `draw/types.fi` describes one |
| `draw/clear.fi` | fills a part of color, depth and stencil with one value |
| `draw/start.fi` | what is the same for all draws of a job |
| `draw/tests.fi` | depth and stencil |
| `draw/colors.fi` | color cache when a target moves to another image |
| `draw/fetch.fi` `draw/shade.fi` `draw/place.fi` | vertex input, shaders and varyings, viewport and rasterizer |

## Rules

- `pen.prepare()` comes before the binding tables of every draw: it may start a new state block, and offsets count from its start.
- Every draw writes its whole state, unless it has the number `Draw.look` of the draw before: then only what `Draw.input` and the numbers of
  the draw itself say. 0 = compare nothing. A new state block or a barrier ends the comparison (`pen.stands`). Besides that nothing is remembered except the address ranges in `fetch.Seen`, the depth and
  stencil buffers in `tests.Bound` and the images of the targets in `colors.Painted`. A target without `mark` is not watched.
- Depth must lie in `tile.Y`, stencil in `tile.stencil_mode()`. Colors and textures may be linear, but filling them is up to three times slower.
- Draws of one job do not see what the others wrote, except their color in the same target. `pen.barrier()` changes that.

## Checking a change

0. `tools/pixel/run.sh` compares `surface.fi` and `draw/tests.fi` with Mesa, word for word.
1. `tools/gpueu/triangles trace <PCI id, decimal> <file>` writes a job without hardware, `tools/gpuref/decode.sh <file>` lets Mesa's
   decoder explain it.
2. `triangles`, `device` and `precision` from `tools/gpueu` on a real device (`tools/qa/hw_walk/push.py` copies them there).
