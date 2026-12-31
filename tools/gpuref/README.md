# tools/gpuref

Mesa's Intel tools as a yardstick for the own driver. Nothing from here ships.

- `build.sh`: builds Mesa in a root of its own (`/root/jarvis/data/gpuref`, other place: `GPUREF`).
- `inside.sh <directory> <program> ...`: runs one of its programs, for example `brw_asm`, `brw_disasm`; exit 77 without a build.
- `tool.sh <source.c> <directory>`: builds a small C program against Mesa's Intel libraries.
- `decode.sh <file>`: explains a job written by `lib/gpu/i915/trace.fi`, command by command (`decode.c`).
- `zink.sh`: adds Mesa's Zink and the conformance tests of OpenGL ES to that root; `gles.py LIBRARY RESULTS` runs them on our Vulkan driver.

Used by `tools/gpueu` and `tools/pixel`.
