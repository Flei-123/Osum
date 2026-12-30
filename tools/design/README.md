# tools/design

The desktop test beds and their driver; many gates in `tools/*/run.sh` call them.

- `audit.sh`, `capture.sh`, `eh5.sh`, `eh6.sh`, `eh6-two.sh` -- build kernel, programs and disk, boot one QEMU machine, run a driving
  script and leave `serial.txt` and the pictures in the output folder.  Usage is in the head of each file.
- `drive.py` -- runs the driving script (`drehbuch=`): one step per line, `drive.py --help` lists the steps.
- `keymap.py` -- QEMU key names per guest layout; a script booting a German system says `layout de` before `tippe`.

Writing a script that stays green and quick:

- Click by name: `klickauf <name>` (or `klicksuche <name> x,y` in a list) uses the place the program itself reports.  A click on
  a fixed position breaks with every new look; the gate `unify` counts those and refuses new ones.
- Photograph a change with `photochange <name> <element>`: it waits until that element looks different from the last photo and
  stands still.  `warte 3` + `foto` shows the old frame when the guest draws slowly.
- Wait for the event: `warteauf <regex> || <deadline>`, or `marke` before the action and `warteneu` after it.  A fixed `warte`
  is too short on a full machine and too long everywhere else.  If time itself has to pass, say why: `warte 12 lock timer is 10 s`.
- The machine ends with the script.  `VM_STOP=guest` keeps it on until the guest switches itself off, for gates that look at what
  happens after the last step.
