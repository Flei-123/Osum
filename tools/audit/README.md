# tools/audit

Read-only architecture audit of the source tree (report: `docs/AUDIT-2026-12.md`).

- `metrics.py [--root DIR]` prints all metrics as JSON (kernel image = import closure of `kernel/kmain.fi` + `kernel/uprog.fi`).
- `ratchet.py` compares against `baseline.json`; metrics may only shrink. After a cleanup run `ratchet.py --update` (it refuses to raise a value).
- `kernsize.py <osum.mb.elf>` prints kernel `.text` size per subsystem (not gated, needs a built ELF).
- Modules: `srctree.py` (tracked files, imports, closure), `dupscan.py` (identical function bodies, helper families), `settingscan.py` (`/etc` config paths and multi-store topics).
- Gate: `tools/audit/run.sh` (row `audit` in `tools/qa/gates.tsv`), 4 planted counter-proofs.
