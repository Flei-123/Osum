# tools/ghost

Gate for the compositor drag ghost (`kernel/ui/wm/wmghost.fi`).

- `run.sh` boots the VM (start through `/root/jarvis/bin/heavy`), drives real mouse drags and judges screenshots at one end point.
- `ghost.txt` is the script: control drag without payload, file drag held, file drag + Esc with the button still down, release.
- `check.py` compares the region next to the pointer: ghost visible while held, gone after Esc and after release. `counter` mode swaps in the control picture and must fail.
