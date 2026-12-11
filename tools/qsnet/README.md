# tools/qsnet

Gates for the quick-settings network page (`kernel/user/qsnet*`).

- `run.sh`: tile opens the page, picture changes, Escape closes (`qsnet`).
- `wifi.sh`: password rules and failed-link handling against the fake 8265 test bed (`qsnetwifi`).
- `list.sh [1|2|15]`: long list, scrolling, inline panels (`qsnetlist`); 15 = 150 percent via EDID. Checks run in `listcheck.py` (page model) and `rowcheck.py` (row geometry from the trace, each name drawn once from OCR words, `--selftest` proves it rejects broken input).
