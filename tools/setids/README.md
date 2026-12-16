# tools/setids

Static uniqueness, range-overlap, single-source, and `kval[]` bounds gate for Settings widget IDs.

- Entry point: `bash tools/setids/run.sh` (registered as `setids` in `tools/qa/gates.tsv`).
- Checker: `tools/setids/check.py` inspects `kernel/user/settings/setids.fi` and all Settings UI `.fi` files.
- Counter-proofs: 5 synthetic mutants in `run.sh` (direct collision, range overlap, stray `const K_*`, `kval[]` overflow, undeclared span).
