# lib/shell

What shell programs (taskbar, quick settings, lock screen, settings) share about the machine.

- `hwcaps.fi`: which hardware exists, and the raw power/display/audio system calls.
- `brightscale.fi`: the brightness scale every display uses (0 = darkest level, 100 = brightest). Gate: `tools/brightscale/run.sh`.
- `hwprobe.fi`: the probing behind `hwcaps`.
- `battery.fi`: the one battery reading every display uses (`poll()` returns a change stamp, plus getters). Gate: `tools/qsbattery/run.sh`.
