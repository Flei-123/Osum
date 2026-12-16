# tools/fpusse

Purpose: verify that `fpu.apply` runs early in `stage_core` (immediately after `descriptor_tables` installs the IDT, and before `pat_wc`, `bootusb`, `hw_scan`, `hw_diag`, and `graphics`) so compiler-emitted SSE instructions (such as `movdqu` for `>=16 B` struct copies) cannot trigger `#UD` (`EXCEPTION 6`) during early driver/hardware init.

## Entry points
- `run.sh`: builds the testbed kernel, runs `check_elf.py` on `k.img.elf`, boots QEMU with `fakewlan fakequ iwlnative` and `nofpu`, and verifies the pinned pre-fix counter-proof (`1d3a6260c`) fails both static and runtime checks.
- `check_elf.py`: decodes the registered init steps from `stage_early`, `stage_core`, and `stage_bus` in the kernel ELF, verifies `fpu.apply` order (after IDT, before `hw_scan`), and checks that zero functions reachable before `fpu.apply` contain SSE/AVX instructions.

## Related gates
- `tools/avx/run.sh` (full FPU/XSAVE/AVX context-switch and `nofpu` gate)
- `tools/lkpi80211/ax201.sh` (AX201 compat + native probe gate)

## nofpu
`nofpu` keeps SSE off for the compiler's own `movdqu` struct copies too, so a `nofpu` boot ends in a `#UD` after the fpu report (e.g. `inputclass.ops_of`); the boot exit code is therefore not 21. The gates only require that the report appears and that no exception precedes it.
