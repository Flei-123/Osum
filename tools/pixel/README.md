# tools/pixel

Gate `pixel`: what the driver tells an Intel GPU about images, compared with `isl`, Mesa's library for image layouts.

- `layouts.fi`: describes random images (levels, layers, cubes, volumes, depth, stencil, four samples per pixel) with `lib/gpu/pixel` and `lib/gpu/gfx` for a device
  that does not exist, and writes one record per image.
- `reference.c`: does the same with isl and compares: format table and promised features, place of every level and slice,
  `RENDER_SURFACE_STATE`, the depth and stencil commands, size and use of the notes beside an image (CCS, MCS, HiZ). The fields of a record are written down at its top.
- `blocks.fi` `blocks.c`: random compressed blocks of every format through `lib/gpu/pixel/unpack`, compared with Mesa's decoders.
- `run.sh`: builds and compares both, then breaks the driver on purpose; each mutant must be noticed. Needs `tools/gpuref`.

Whether the pixels themselves are right is the job of `tools/vulkan` and `tools/gpueu`.
