# tools/netsym

Gate `netsym` (`run.sh`, judged by `check.py`): the Wi-Fi fan (fUi `ds_symbol` via `kernel/user/netsym/wifisym.fi`) in the tray and the battery tile on the lock and the sign-in screen, on the fake Intel adapter joined to the fake AP.

- `tray` / `tray2` / `tray3` (scale 1 / 2 / 3): fan drawn, shading matches the level; with the demo battery and volume the fan shares middle line (<= 1 px), height and stroke with the speaker and the battery (`check.py inks`).
- `traymut`, `trayold`, `locknobat`, `signinnobat`: counter-proofs (no Wi-Fi column, the fan a quarter cell below its middle line, no battery table) must go red.
- Caller: `tools/qa/gates.tsv` row `netsym`. Pictures and traces come from `tools/design/audit.sh` / `tools/alltag/build.sh`.
