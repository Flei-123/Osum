# bridgehang

Gate: a command that hangs for good (blocked sleep, `fetch` stuck in a network read against a
server that trickles one byte every 5 s) must neither silence the jarvisd helper nor stay alive.

- Entry point: `bash tools/bridgehang/run.sh` (QEMU guest + fake bridge in a network namespace, ~2 min, run via `bin/heavy`).
- `dribble.py`: the trickling HTTP server. `../bridgerecon/fakebridge.py` hands the jobs out one by one (`--job` is repeatable) and logs each `done` result.
- Checks: heartbeat (`alive`) keeps coming during the hang, the command is killed at `command_timeout` (exit 124), `fetch -t <s>` ends itself with "fetch: timed out", the next job still runs in the same session, the supervisor never has to kill the worker. Counter-proof: the same checks on a log without heartbeat/kill turn red.
- Code under test: `kernel/app/jarvisd/jdcmd.fi` (`wait_child`, supervisor), `jdbeat.fi`, `kernel/app/fetch.fi` (total transfer limit).
- Related gates: `beat` (heartbeat while the main loop is frozen), `bridgelong` (long command vs. watchdog), `bridgerecon` (reconnect).
