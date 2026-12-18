# uiaudit

Static UI audits (no VM). Gate `uiaudit` (`bash tools/uiaudit/run.sh`).

- `audit.py`: Settings sources — word buttons, developer values, doubled controls.
- `layout.py`: every `fuiscene.row` that holds a list/table next to another block must be `fuiscene.split` (children pinned to the top edge; a centred row shifts the shorter block by half the height difference).
- `statecolor.py`: ratchet for the one state painter (`kernel/user/fuiscene/fssurface.fi`): outside fuiscene no file may colour hover/pressed/selected/focus (`T_BTNHI`, `T_BTNDN`, `T_FOCUS`, raw `TS_HOT`/`TS_DOWN`, direct `focus_ring`). `BASELINE` lists the remaining files with a reason; counts may only sink (a lower real count is red until the baseline is lowered).
- `ssim.py`: mockup comparison for a screenshot (`UIAUDIT_SHOT`).

Both audits carry counter-proofs in `run.sh` (doctored copies must be red).
