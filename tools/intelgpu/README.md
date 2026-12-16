# tools/intelgpu

Host gate for `lib/gpu/intel` (row `intelgpu` in `tools/qa/gates.tsv`): `run.sh` compiles every library module with `--profile=kernel`, builds the oracles and runs mutation counter-proofs (`mutate <name> <module> '<sed>'` must turn the oracle named by `ORACLE=` red; the mutation must change the file).

- Gen9 (real HP HD 620 register image, EDID and DPCD): `oracle.fi`, `phase2.fi`, `flush.fi`, `display.fi`, `probe.fi`, `vblank.fi`; engine and PPGTT models: `engine.fi`, `ppgtt.fi`, `rcs*.fi`, `spin.fi`, `rc6.fi`.
- Gen12 render context: `rcs12ctx.fi` (Tiger Lake render image against Linux `gen12_rcs_offsets`: block layout, registers, NOP gaps, closing command; mutants `r12_*`).
- Gen12 blitter: `engine12.fi` (Tiger Lake BCS model: ELSQ, context restore from the LRI list, status page buffer, 4-level page walk; spinner hang + reset + recovery, strike policy, proven-engine default; mutants `en12_*`).
- Gen11/12: `gen12.fi` (ids, display map, scanout check, native policy; synthetic registers) and `surface.fi` (real Surface Laptop 4 / Tiger Lake firmware register image and DPCD reply read on 11.12.2026, run through the display map, scanout check, snapshot, cursor DDB guard, PSR guard, frame counter and AUX parser).
- `cursor_fallback.fi`, `hpselftest.sh`, `kernel_order.py`: cursor/fallback model and kernel step-order checks.

Add a device image: read it with `/bin/regdump <bdf> 0 <hexoff> <n>` (read-only), decode it independently of the library, put the values into a new oracle, register it with `run_oracle` and add mutants. Do not edit `run.sh` while a gate run is in progress (bash reads it incrementally). Kernel side: `tools/intelgpukernel` (QEMU, no GPU present). Hardware notes: `docs/INTEL-GPU.md`.

- Coherence probe, compositor policy and render scaffold (`docs/INTEL-GPU.md` 19.7 and 20.1): `cohprobe.fi` (cache model with snooping and non-snooping aliases, mutants `coh_*`), `comppolicy.fi` (mutants `cp_*`), `rcspool12.fi` (pool, proof batch interpreter, ring batch start, render-domain allow-list, mutants `r12p_*`), `rcsflow12.fi` (the real engine library bringing up the render engine in a small hardware model: setup, fence, batch with a stored magic, deliberate hang, render-domain reset, recovery; every register write passes the allow-list and a denied write fails the gate; mutants `r12f_*`; section 20.2). The EU kernels under `tools/gpueu` are assembled and compared with their frozen words at the end of `run.sh`. Kernel side: gates `intelgpukernel` and `intelgpucomp` (`tools/intelgpucomp`).
