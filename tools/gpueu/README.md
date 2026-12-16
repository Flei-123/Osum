# tools/gpueu

Execution-unit (EU) kernels for the Intel render engine and the host tools that build them (`docs/INTEL-GPU.md` section 20.3).

- `build_brw_asm.sh`: builds Mesa's `brw_asm` and `brw_disasm` from a pinned Mesa release into `$GPUEU_BIN` (default `/root/jarvis/data/gpueu/bin`); run it through `/root/jarvis/bin/heavy`, about 3 minutes. Mesa 22.3.6 aborts on every Gen12 instruction, so the pin is 24.2.8.
- `asm.sh <kernel>.asm`: assembles one kernel and prints C words; the platform comes from the file name (`*.tgl.asm` Tiger Lake, everything else Gen9) and the disassembly must hold no invalid instruction.
- `kernels/`: the sources (`.asm`) and their frozen words (`.hex`); a changed word is a reviewed change, not a rebuild side effect. `ps_solid.asm` is Gen9, `ps_solid.tgl.asm` and `ps_blend.tgl.asm` are Tiger Lake pixel shaders (constant colour to render target 0; the second has alpha 0.5 for the blended rectangle).
- `genxml_packets.py` and `packets12.tsv`: the Tiger Lake command header table (name, length in dwords, header dword, engine; 242 commands) derived from the genxml of the same Mesa release by following the `<import>` chain of `gen12.xml`. `python3 -I genxml_packets.py <genxml dir> > packets12.tsv` regenerates it; `--check packets12.tsv` compares the MI headers the repo already runs on silicon against it. Every 3D packet of E4d is checked against this table before it is written (`3DSTATE_PS` 12 dwords, `3DSTATE_VS` 9, `3DPRIMITIVE` 7, `PIPE_CONTROL` 6, `STATE_BASE_ADDRESS` 22, `PIPELINE_SELECT` 1).
- Gate: the last section of `tools/intelgpu/run.sh` (assemble, compare with the frozen words, controls for a broken kernel, a changed immediate, a wrong platform and a dropped dependency annotation, the genxml header check with a control).
