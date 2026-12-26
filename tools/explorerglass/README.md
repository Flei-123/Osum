# tools/explorerglass

Gate of the file manager's look. `run.sh` starts two machines: one with the files of the design pictures, whose start page and
folder view must match `design/*.png` (window area, at least 90 % of the pixels at most 8 of 255 away), and one in light mode at
150 % for the panes, the translated names and the keyboard way into a folder.

- `mkdata.py OUT` the files, times and the 32 GB stick of the design (mkfs arguments in `OUT/specs`)
- `compare.py SHOT DESIGN SHEET` the share of matching pixels; `SHEET` shows design, machine and difference
- `design/` the accepted pictures, cut to the window (fUi example `examples/fui_apps/explorer`)
