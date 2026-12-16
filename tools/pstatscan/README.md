# tools/pstatscan

Lint gate: every loop over the kernel task table (`SYS_PSTAT` + `P_STATE`) in `kernel/user` must run to the last
slot (512, `ksproc.MAX_TASKS`). A shorter scan misses tasks in higher slots: on the Surface the taskbar sits in
slot 32, so `ota boot` never found it and never confirmed a trial kernel (r1460).

- `lint.py <root> <baseline>`: prints the flagged files; exit 1 for a new one or a stale baseline line.
- `baseline.txt`: files that still have the bug (ratchet, only shrinks).
- `run.sh`: the gate (counter-proofs: planted 32-slot scan, the pre-fix `otacmd.fi` from git).
