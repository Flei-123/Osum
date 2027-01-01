# lib/gpu/gfx

Command streams for Intel GPUs, Gen9 and Gen12.0: what stands in a job, from the first register to the draw. Users: `lib/vulkan/intel`
and the device tests in `tools/gpueu`.

| file | job |
|---|---|
| `stream.fi` | command buffers and the state block of one job |
| `ring.fi` | buffers that serve one job after the other, as soon as the GPU is through with them |
| `base.fi` | registers, caches, base addresses, switch between draws and compute |
| `surface.fi` | buffers and images (levels, layers, cubes, volumes) as a shader or a target sees them |
| `side.fi` | the notes beside an image (CCS for colors, MCS for colors with four samples, HiZ for depth): their size, and which blocks are clear or compressed |
| `tile.fi` | how images lie in memory, copies between tiles and rows |
| `sampler.fi` | how a texture is read: filters, wrap modes, levels, comparison |
| `program.fi` | compiled shaders in GPU memory; `Sources` and `Set` = the shaders of a draw |
| `threads.fi` | memory for the threads of shaders that do not get by with registers |
| `compute.fi` | runs a compute shader |
| `draw/pen.fi` | entry for draws; `draw/types.fi` describes one |
| `draw/clear.fi` | fills a part of color, depth and stencil with one value |
| `draw/fast.fi` | clears a whole image by its notes alone, and writes the notes back into the pixels (resolve); Gen9 |
| `draw/copy.fi` | copies a rectangle from one image to another; rows of a buffer are a linear image. Also mixes four samples to one, and takes them apart for those that cannot read the notes |
| `draw/cover.fi` | what the draws of the driver itself share: one large triangle, cut to an area |
| `draw/start.fi` | what is the same for all draws of a job |
| `draw/tests.fi` | depth and stencil |
| `draw/samples.fi` | how many samples a pixel has, and which of them may be written |
| `draw/colors.fi` | color cache when a target moves to another image |
| `draw/between.fi` | tessellation and geometry shaders |
| `draw/urb.fi` | how much of the memory between the stages each of them gets |
| `draw/fetch.fi` `draw/shade.fi` `draw/place.fi` | vertex input, shaders and varyings, viewport and rasterizer |

## Rules

- `pen.prepare()` comes before the binding tables of every draw: it may start a new state block, and offsets count from its start.
- Every draw writes its whole state, unless it has the number `Draw.look` of the draw before: then only what `Draw.input` and the numbers of
  the draw itself say. 0 = compare nothing. A new state block or a barrier ends the comparison (`pen.stands`). Besides that nothing is remembered except the address ranges in `fetch.Seen`, the depth and
  stencil buffers in `tests.Bound` and the images of the targets in `colors.Painted`. A target without `mark` is not watched.
- Depth must lie in `tile.Y`, stencil in `tile.stencil_mode()`. Colors and textures may be linear, but filling them is up to three times slower.
- Constants reach the shaders by push on Gen9 (`gen.Push`, `Draw.vertex_push`): the hardware reads whole blocks and knows no end of a buffer, so
  the caller hands over a copy when the buffer ends too early. Gen12 reads them from the binding table.
- A pipeline whose stages cannot get the memory they need (`urb.is_enough`) does not run here; `shade.can_run` says so when it is built.
- Four samples per pixel: a color has a slice for each sample, depth and stencil are woven (`lib/gpu/pixel/weave.fi`). Width, height and slices
  of a `surface.Image` count whole pixels in both cases.
- An image with `Image.side` may only be used by those that know the notes. Everybody else needs a resolve before.
- Draws of one job do not see what the others wrote, except their color in the same target. `pen.barrier()` changes that.

## Checking a change

0. `tools/pixel/run.sh` compares `surface.fi` and `draw/tests.fi` with Mesa, word for word.
1. `tools/gpueu/triangles trace <PCI id, decimal> <file>` writes a job without hardware, `tools/gpuref/decode.sh <file>` lets Mesa's
   decoder explain it.
2. `triangles`, `device` and `precision` from `tools/gpueu` on a real device (`tools/qa/hw_walk/push.py` copies them there).
