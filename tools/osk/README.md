# tools/osk

Gate `osk` for the on-screen keyboard (`kernel/user/osk.fi`, helper `kernel/user/osktest.fi`).

- `run.sh` locale and image checks, then the full scene (`new`), the counter-proof (`bad`, `osk badscan`) and a window-fit check at 125/150/200 %. Start through `/root/jarvis/bin/heavy`.
- `shot.sh` boots one VM. `OSK_SCALE=100|125|150|200` picks the scale (fractional scales come from the EDID monitor size), `OSK_SCENE` the script. `osktest` starts at boot via `wigapp` so its serial lines reach the judge.
- `scene.txt` clicks keys and takes pictures; `fit.txt` only waits for the keyboard and takes one picture.
- `check.py` judges serial lines and pictures; mode `fit` only checks that every key lies inside the keyboard window and the window inside the screen, `badscan` is the counter-proof.
