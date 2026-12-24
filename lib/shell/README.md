# lib/shell

What shell programs (taskbar, quick settings, lock screen, settings) share about the machine.

- `hwcaps.fi`: which hardware exists, and the raw power/display/audio system calls.
- `hwprobe.fi`: the probing behind `hwcaps`.
- `battery.fi`: the one battery reading every display uses (`poll()` returns a change stamp, plus getters). Gate: `tools/qsbattery/run.sh`.
