# kernel/user/fas

Self-hosted x86-64 assembler (`/bin/fas`). `kernel/user/fas.fi` keeps `u_start` only; the rest of the program lives here.

- `fasbase`: section ids, limits, shared statics.
- `fasemit`: byte emission, labels, name hashing, cursor/text helpers.
- `fasenc`: operand parsing, REX/ModRM helpers.
- `fasops`: opcode tables and arithmetic/shift/jump encodings.
- `fassse`: SSE/vector encodings.
- `fassimd`: the vector instructions of compiled Firn code, one row per mnemonic.
- `fascode`: `kodiere`, the instruction encoder.
- `fascmd`: directives and command lines.
- `fasleb`: `.uleb128` (gate `k16` assembles every program, which uses it).
- `fasbuild`: line loop, header/ELF writing, file I/O.

Gates: `selfhost`, `selfhostsse`, `k16`. Proof of the split: `tools/structure/disdiff.py` over `progdis` of the old and the new program (all functions identical).
