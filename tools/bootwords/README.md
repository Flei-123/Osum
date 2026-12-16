# tools/bootwords

- `gen.py`: generates `docs/bootwords.md` from the kernel sources (`--check` for the gate).
- `check.py`: static lint. A new numeric `M_*` in `kernel/lib/modes/modeadhoc.fi` must be absent from `adhoc.txt`
  (ratchet: the list only shrinks), every word constant needs a reader (exceptions with reasons in `noreader.tsv`),
  every registry word needs one category. `BOOTWORDS_ROOT` points the lint at a mutated tree for counter-proofs.
- `drop.py`: removes words from one `kernel/lib/modes/words_<group>.fi` (constants, export entries, the four tables, `COUNT`, array lengths). Delete the readers first, then regenerate the doc with `gen.py` and prove the build with `tools/structure/disdiff.py`.
- `run.sh`: gate `bootwords` (doc, lint, 5 counter-proofs). Registry itself: `kernel/lib/modes/README.md`.
