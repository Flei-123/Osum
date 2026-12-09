# tools/bootwords

- `gen.py`: generates `docs/bootwords.md` from the kernel sources (`--check` for the gate).
- `check.py`: static lint. A new numeric `M_*` in `kernel/lib/modes/modeadhoc.fi` must be absent from `adhoc.txt`
  (ratchet: the list only shrinks), every word constant needs a reader (exceptions with reasons in `noreader.tsv`),
  every registry word needs one category. `BOOTWORDS_ROOT` points the lint at a mutated tree for counter-proofs.
- `run.sh`: gate `bootwords` (doc, lint, 5 counter-proofs). Registry itself: `kernel/lib/modes/README.md`.
