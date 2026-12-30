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
| `dynamic.fi` | finds variables indexed at run time |
| `mem.fi` | variables, access chains, interface, buffers, image handles |
| `alu.fi` `bits.fi` `wide.fi` | arithmetic, conversions, vectors, matrices, bit fields, high words |
| `length.fi` | size of the array at the end of a buffer |
| `glsl.fi` `pack.fi` `matrix.fi` | GLSL.std.450 |
| `image.fi` `texel.fi` | texture reads, reads from buffer views |
| `flow.fi` `switch.fi` `nest.fi` `phi.fi` | control flow, exits through several loops, phis, inlined calls |

## Slots

- Shader interface: `location * 4 + component` below 128. Built-ins: Position 128, PointSize 132, ClipDistance 136, VertexIndex 144,
  InstanceIndex 145, FragCoord 148, PointCoord 152, FrontFacing 154, FragDepth 156, compute ids 160-176, CullDistance 180.
- Buffers and textures: `set * 32 + binding` with set < 7; push constants are buffer 255, the sizes of textures
  253 (CPU only). Buffer 252 has a word for every slot: the bytes of a storage buffer, or log2 of the bytes of a pixel of a buffer view.

Not supported yet (reported as `F_UNSUPPORTED`): storage images, atomics, texture gradients and offsets, shadow samplers, arrays of
textures, 16 and 64 bit types.

Tests: `tools/spirv/ir/run.sh` (gate `spirvir`).
