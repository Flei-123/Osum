# tools/vplaysubs

Gate for the player's subtitles, sound track choice and seek bar preview (`kernel/user/vplay/`).

- `run.sh`: entry point (gate `vplaysubs` in `tools/qa/gates.tsv`). Host part: fuzzed subtitle files and
  the terminator check for menu texts; QEMU part: three booted walks.
- `walk.txt`, `look.txt`: the drive scripts (one full walk; light/dark and 100/200 % looks).
- `check.py`: judges serial log and screenshots. `subprobe.fi`: reads one subtitle file on the host.
