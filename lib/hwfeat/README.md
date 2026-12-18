# lib/hwfeat

Pure logic of the hardware feature ladder, shared by the kernel (`kernel/diag/feat`) and the host oracle.

| File | Job |
|---|---|
| `featstate.fi` | packed state in one u64 (strikes, confirmed, banned per feature, armed feature, clean-shutdown flag): `add_strike`, `confirm`, `retry`, `settle_previous`, `pick_next`, `merge`, `plausible` |
| `featjrn.fi` | the 93-byte journal text (`osumfeat 1`, hw, state, why, seq, FNV-1a checksum): `render`, `parse` |

No hardware, no file access. Oracle + mutants + cross check against `tools/hwfeat/journal.py`: `bash tools/hwfeat/run.sh host`.
