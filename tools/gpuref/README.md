# tools/gpuref

Mesa's Intel tools as a yardstick for the own driver. Nothing from here ships.

- `build.sh`: builds Mesa in a root of its own (`/root/jarvis/data/gpuref`, other place: `GPUREF`).
- `run.sh <directory> <program> ...`: runs one of its programs, for example `brw_asm`, `brw_disasm`; exit 77 without a build.
- `decode.sh <file>`: explains a job written by `lib/gpu/i915/trace.fi`, command by command (`decode.c`).

Used by `tools/gpueu`.
