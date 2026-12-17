# lib/ptraccel

Pointer ballistics as pure fixed-point arithmetic (no kernel dependencies).

- `winaccel.fi` Windows "Enhance pointer precision": the published SmoothMouseXCurve/YCurve knee points, velocity from the nominal report rate and device dpi, gain in 1/256 units (`gain_q8`). Model and constants: docs/INPUT.md section 4b.
- Callers: `kernel/drv/hid/ptrcfg.fi` (`gain`).
- Gate: `tools/ptrcfg/run.sh` (host oracle `tools/ptrcfg/winaccel_oracle.fi` vs `tools/ptrcfg/winaccel_ref.py`, four mutants).
