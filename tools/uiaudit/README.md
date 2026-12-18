# uiaudit

Static UI audits (no VM). Gate `uiaudit` (`bash tools/uiaudit/run.sh`).

- `audit.py`: Settings sources — word buttons, developer values, doubled controls.
- `layout.py`: every `fuiscene.row` that holds a list/table next to another block must be `fuiscene.split` (children pinned to the top edge; a centred row shifts the shorter block by half the height difference).
- `ssim.py`: mockup comparison for a screenshot (`UIAUDIT_SHOT`).

Both audits carry counter-proofs in `run.sh` (doctored copies must be red).
