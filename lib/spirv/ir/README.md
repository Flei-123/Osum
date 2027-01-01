# lib/spirv/ir

Translates a parsed SPIR-V module into the shader intermediate language `lib/gpu/ir`. Entry point: `translate.translate`.

| file | job |
|---|---|
| `translate.fi` | entry point, repeats the pass until no construct needs another one-shot loop, verifies the result |
| `state.fi` | translation state, id -> values, scopes |
| `types.fi` | composite types as flat rows of scalars, interface slots, byte offsets |
| `uses.fi` | finds ids used outside their own block |
| `specialize.fi` | specialization constants become plain ones; runs in front of the parser |
| `interface.fi` | interpolation of the fragment inputs |
| `interpolate.fi` | fragment inputs at another place in the pixel |
| `dynamic.fi` | finds variables indexed at run time |
| `mem.fi` | variables, access chains, interface, buffers, shared memory |
| `slots.fi` | slot of an input or output |
| `atomic.fi` | atomics and barriers |
| `handle.fi` | which image and sampler an id stands for |
| `alu.fi` `bits.fi` `wide.fi` `quantize.fi` | arithmetic, conversions, vectors, matrices, bit fields, high words, rounding to 16 bit floats |
| `length.fi` | size of the array at the end of a buffer |
| `glsl.fi` `matrix.fi` | GLSL.std.450 |
| `image.fi` `picture.fi` | reads and writes of images; their sizes and levels |
| `target.fi` | the color that is already there |
| `feedback.fi` | outputs that go to a buffer |
| `flow.fi` `switch.fi` `nest.fi` `phi.fi` | control flow, exits through several loops, phis, inlined calls |

## Slots

- Shader interface: `location * 4 + component` below 128. Built-ins: Position 128, PointSize 132, ClipDistance 136, VertexIndex 144,
  InstanceIndex 145, FragCoord 148, PointCoord 152, FrontFacing 154, SampleId 155, FragDepth 156, bit of the sample 158, compute ids 160-176, SamplePosition 178, CullDistance 180.
- Every sample of a pixel has its own run of the pixel shader. The samples of an image lie in layers behind each other: `layer * 4 + sample`.
- Buffers and textures: `set * 32 + slot` with set < 7. Push constants are buffer 255, triangles 254. Three more only exist on the CPU:
  253 has a record for every texture unit (`gpu/cpu/texture/unit.fi`), 252 the bytes of every storage buffer, 251 the size of every image.

Not supported yet (reported as `F_UNSUPPORTED`): writing single samples, arrays of buffers with a computed index, 16 and 64 bit types.

Tests: `tools/spirv/ir/run.sh` (gate `spirvir`).
