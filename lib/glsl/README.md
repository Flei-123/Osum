# lib/glsl

Translates shaders of OpenGL ES 2.0 to 3.2 (GLSL ES 1.00 to 3.20) and of OpenGL 2.1 to 3.3 (GLSL 1.20 to 3.30) into SPIR-V, which then takes the way of every other shader
(`lib/spirv`, `lib/spirv/ir`, `lib/gpu/ir`). One pass over the text, no syntax tree: every expression writes its instructions at once.

    var u: unit.Unit = unit.unit_new(unit.VERTEX)
    compile.compile(&u, text, length)     // unit.failed(&u): the messages are in u.log.text
    assemble.words(&u, &decorations, &words)
    unit.unit_free(&u)

| file | job |
|---|---|
| `compile.fi` | entry point |
| `desktopversion.fi` `desktopwords.fi` `desktopvars.fi` `olderlines.fi` | GLSL without ES: versions, keywords, variables, old functions |
| `pre.fi` `macros.fi` `paste.fi` `condition.fi` `extensions.fi` | preprocessor |
| `scan.fi` `words.fi` `names.fi` `log.fi` | tokens, keywords, numbers for names, messages |
| `unit.fi` | everything known about the shader at hand; the ports are what other stages and the application connect to |
| `types.fi` `packing.fi` `shape.fi` | types, their std140 layout, their form in SPIR-V |
| `module.fi` `assemble.fi` | writer of instructions, the finished module |
| `declare.fi` `qualifier.fi` `block.fi` `ioblock.fi` `blockvalue.fi` `crossing.fi` `typing.fi` `function.fi` `call.fi` | declarations |
| `statement.fi` `loops.fi` | statements |
| `expr.fi` `value.fi` `refer.fi` `indexing.fi` `construct.fi` `operate.fi` `logic.fi` | expressions |
| `conversion.fi` `overload.fi` | from one kind of number to another, and which function of a name is meant then |
| `image.fi` `imageformat.fi` `atomic.fi` `counter.fi` | images, atomics, atomic counters |
| `fold.fi` `foldmath.fi` | constant expressions |
| `library.fi` `newer.fi` `builtin.fi` `texture.fi` `predefined.fi` `limits.fi` | functions, variables and limits of the language |
| `places.fi` | places in textures of one dimension and in rectangles |
| `rows.fi` | which way the rows of the picture are counted |
| `samples.fi` `interpolate.fi` | samples of a pixel, inputs at another place of it |
| `fetch.fi` | colors that are already there: `inout`, `gl_LastFragData` |
| `mixing.fi` `blendmode.fi` | advanced blend equations: text in the language itself, put behind the shader |
| `link.fi` | the two stages of a program: do they fit, which locations do they get |

Rules:
- Uniforms outside of blocks lie in one block of their own (`default_block`); the offsets are in the ports.
- Id 0 of a port or symbol: declared, but never used. Nothing is written for it.
- `gl_Position` goes from OpenGL's depth of -w..w to Vulkan's 0..w at the end of the entry point (`assemble.fi`).
- After an error there are only END tokens, so every loop ends by itself.
- Only what the text says statically counts: `gl_FragColor` in a function nobody calls is still used.

Used by `lib/gles`. Tests: `tools/glsl/run.sh` (gate `glsl`).
