# flowtest

Host tests of the flows (`../shim/src/flow.h`): deferred work and interrupt threads that wait for locks. One
freestanding binary, one process per case (`flowtest <case>`, `flowtest list`), because a broken rule hangs or faults.

| File | Cases |
|---|---|
| `flowtest.c` | harness: clock, console, case registry (`FLOW_CASES` in `flowtest.h`) |
| `commit_cases.c` | the HP hang of 25.12. with the unmodified `drm_modeset_lock.c`: a blocking commit holds every modeset lock, flushes its queue and waits for the vblank while the hotplug poll item wants `connection_mutex` |
| `lock_cases.c` | mutex, rwsem, semaphore: only the waiter parks, cycles are reported at once, endless waits end |
| `ww_cases.c` | wait-die between flows; no return without the lock |
| `work_cases.c` | ordered queues, one instance at a time, cancel, flush, destroy, drain, kthread workers |
| `irq_cases.c` | threaded handlers that wait, `free_irq` |

A case whose name ends in `_halts` must die of the trap (SIGILL) after the report. Gate: `tools/lkpiflow`.
