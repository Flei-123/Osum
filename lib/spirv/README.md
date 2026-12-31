# lib/spirv

Reads SPIR-V modules. Whatever an application hands over is refused with an error or safe to translate.

| file | job |
|---|---|
| `spv.fi` | opcode and enum numbers |
| `parse.fi` | header, instruction stream, id table; error codes |
| `layout.fi` | Offset, ArrayStride, BuiltIn decorations |
| `validate.fi` | entry point `validate`: module order, functions, blocks |
| `globals.fi` | types, constants, module variables |
| `check.fi` | questions about types shared by all rules |
| `operands.fi` `extinst.fi` | operand types per instruction, GLSL.std.450 |
| `workgroup.fi` | size of the workgroups of a compute shader |
| `images.fi` `atomics.fi` | where the operands of image instructions stand; rules for images and atomics |
| `imageformat.fi` | the texel format of a storage image, also from the note `lib/glsl` leaves where SPIR-V has no name for it |
| `cycles.fi` | ways back only to loop headers |
| `ir/` | translation into `lib/gpu/ir` |

`validate` must run before `ir/translate`. Used by `lib/vulkan/vkshader.fi`.

Tests: `tools/spirv/run.sh` (gate `spirv`), `tools/spirv/ir/run.sh` (gate `spirvir`).
