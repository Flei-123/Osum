# tools/gpueu

Execution-unit (EU) kernels for the Intel render engine and the host tools that build them (`docs/INTEL-GPU.md` section 20.3).

- `build_brw_asm.sh`: builds Mesa's `brw_asm` and `brw_disasm` from a pinned Mesa release into `$GPUEU_BIN` (default `/root/jarvis/data/gpueu/bin`); run it through `/root/jarvis/bin/heavy`, about 3 minutes. Mesa 22.3.6 aborts on every Gen12 instruction, so the pin is 24.2.8.
- `asm.sh <kernel>.asm`: assembles one kernel and prints C words; the platform comes from the file name (`*.tgl.asm` Tiger Lake, everything else Gen9) and the disassembly must hold no invalid instruction.
- `kernels/`: the sources (`.asm`) and their frozen words (`.hex`); a changed word is a reviewed change, not a rebuild side effect. `ps_solid.asm` is Gen9, `ps_solid.tgl.asm` and `ps_blend.tgl.asm` are Tiger Lake pixel shaders (constant colour to render target 0; the second has alpha 0.5 for the blended rectangle).
- Gate: the last section of `tools/intelgpu/run.sh` (assemble, compare with the frozen words, controls for a broken kernel, a changed immediate, a wrong platform and a dropped dependency annotation).
