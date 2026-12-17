# tools/ptrcfg

Gate for pointer speed, "Enhance pointer precision", natural scrolling and pointer size.

- `run.sh` reference (`ref.py`), schema/locale checks, host curve oracle with mutants, kernel `ptrcfg:` lines compared with the reference.
- `ref.py` independent integer model of `kernel/drv/hid/ptrcfg.fi`; `winaccel_ref.py` the same for `lib/ptraccel/winaccel.fi` (also `--table`, `--check`).
- `winaccel_oracle.fi` host program printing the lib's gain table.
- Related: `lib/ptraccel`, `kernel/drv/hid/ptrcfg.fi`, `docs/INPUT.md` 4b.
