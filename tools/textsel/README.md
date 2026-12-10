# textsel

Guest gate for text selection in fUi entries (`kernel/user/fuiscene/fsedit.fi`).

- `run.sh [odb-image]`: boots an ODB=1 image (builds its own when none is given), logs in, starts `widgetdemo` (its two entries print `e1=[..] e2=[..]` to a log file) and drives it with injected mouse and keys: double click on a word, drag, Shift+Left, Ctrl+A/C/V/X. Each case checks the resulting entry text. One more case compares screenshots of the entry (plain, selected, collapsed) to prove the highlight is drawn and removed.
- Needs `tools/fuilayout/drive.py` (VM boot and login helpers). Run through `/root/jarvis/bin/heavy`.
