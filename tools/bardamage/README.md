# bardamage

Gate for the partial task bar pass (`kernel/user/taskbar/tbbarpass.fi`, `tbbarstate.fi`, `tbbarcheck.fi`).
`run.sh` boots one machine with `damage_check=1` in the taskbar config and drives `scenario.txt` (hover, press,
launch animation). After every partial pass the taskbar paints the full bar again and prints
`taskbar: damage check n=<k> diff=<pixels>`; `check.py` wants at least 8 checks and no difference.
`run.sh mutant` sets `damage_check=3` (partial passes skip the frame repaint, old plates stay): the check must report differences. `damage_check=2` (skip the overlay nodes) differs only while a ghost or hint plate is on screen; the scenario does not guarantee that.

Run: `bash /root/jarvis/bin/heavy bash tools/bardamage/run.sh [ok|mutant|all]`.
