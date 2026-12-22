# tools/smoke

The mandatory quick boot (gate `smoke`): one VM, the real desktop, Settings and Terminal opened through the start menu.

- `run.sh`  entry point (run through `heavy`); builds only the programs the script touches.
- `apps.txt`  input script for `tools/design/drive.py`.
- `judge.py`  verdict on the serial log; `--selftest` proves that each check can turn red.

Not covered here, run before a merge: taskbar edges and dragging (`smoke-desktop`), widgets, explorer and name index
(`smoke-k15`), PS/2 wheel and right click (`smoke-ps2`).
