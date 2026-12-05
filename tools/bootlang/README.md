# bootlang

Gate: the osboot menu follows the `lang` line of osboot.cfg (de/en, unknown code falls back to en).

- Run: `/root/jarvis/bin/heavy bash tools/bootlang/run.sh` (OVMF + stick build, 4 cases).
- Code: `boot/common/bootmsg.fi`, installer stamp `kernel/user/bootlangw.fi`.
