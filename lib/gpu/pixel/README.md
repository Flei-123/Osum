# lib/gpu/pixel

What a pixel is, for everybody who touches images: the CPU renderer (`lib/gpu/cpu`), the GPU commands (`lib/gpu/gfx`), the shader
translator (`lib/spirv/ir`) and the Vulkan driver (`lib/vulkan`). Nobody else may know how a format stores its components.

| file | job |
|---|---|
| `format.fi` | the table of formats: components, bits, kind, number of the hardware |
| `codec.fi` | stored pixel <-> four numbers, as `gpu.ir` |
| `pack.fi` | single components: normalized integers, 16 bit floats |
| `places.fi` | where the samples of a pixel lie |
| `weave.fi` | how depth and stencil with four samples lie: the samples of 2x2 pixels as one block of 4x4 |
| `sheet.fi` | where the levels and slices of an image lie |
| `unpack/` | compressed blocks -> single pixels: `unpack.fi` is the entry; `etc2.fi`, `bc.fi` (BC1 to BC5), `bc6.fi`, `bc7.fi` with `subsets.fi`, `astc.fi` with `lines.fi` and `sequence.fi`; `bits.fi` reads fields |

Tests: `tools/pixel/run.sh` (gate `pixel`): the table and the sheets against Mesa. The codec is checked by the pictures of gate
`vulkan` and by gate `vulkancts`.
