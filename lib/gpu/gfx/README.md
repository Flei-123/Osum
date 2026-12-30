# lib/gpu/gfx

Command streams for Intel GPUs, Gen9 and Gen12.0: what stands in a job, from the first register to the draw. Users: `lib/vulkan/intel`
and the device tests in `tools/gpueu`.

| file | job |
|---|---|
| `stream.fi` | command buffers and the state block of one job |
| `base.fi` | registers, caches, base addresses, switch between draws and compute |
| `surface.fi` | buffers and images as a shader sees them |
| `program.fi` | compiled shaders in GPU memory; `Set` = the shaders of a draw |
| `compute.fi` | runs a compute shader |
| `draw/pen.fi` | entry for draws; `draw/types.fi` describes one |
| `draw/clear.fi` | fills a part of a target with one color |
| `draw/start.fi` | what is the same for all draws of a job |
| `draw/fetch.fi` `draw/shade.fi` `draw/place.fi` | vertex input, shaders and varyings, viewport and rasterizer |

## Rules

- `pen.prepare()` comes before the binding tables of every draw: it may start a new state block, and offsets count from its start.
- Every draw writes its whole state. Nothing is remembered between draws except the address ranges in `fetch.Seen`.
- Rows of an image follow each other in memory (linear). No depth buffer, no blending yet.

- Draws of one job do not see what the others wrote, except their color in the same target. `pen.barrier()` changes that.

## Checking a change

1. `tools/gpueu/triangles trace <PCI id, decimal> <file>` writes a job without hardware, `tools/gpuref/decode.sh <file>` lets Mesa's
   decoder explain it.
2. `triangles`, `device` and `precision` from `tools/gpueu` on a real device (`tools/qa/hw_walk/push.py` copies them there).
