# tools/qa/profile

Where does the time of a gate go? Measure first, then change a shared component.

- `gateprof.py <out-prefix> <limit-s|0> <command...>` runs one command and samples its process tree twice a second:
  state per interval (busy by kind, idle with or without a running guest), CPU per kind, every process with its command
  line and lifetime. Writes `<prefix>.json` and `<prefix>.log`. Run it inside `heavy`, so the queue wait is not measured:
  `/root/jarvis/bin/heavy python3 -I tools/qa/profile/gateprof.py /tmp/x/notepad 0 bash tools/notepad/run.sh`
- `summary.py <prefix>.json...` states, guests, compilers and host sleeps of each result.
- `vmgroups.py [out.json]` static grouping of the VM gates by what forces a guest of their own and by boot words.

Gate times with queue wait apart from run time: `tools/qa/gates.sh` writes both to `~/.cache/osum-gates/times.tsv`.
