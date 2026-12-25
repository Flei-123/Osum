# tools/lkpiflow

Gate `run.sh` (host only, needs the cached 6.12.101 tarball like `drmlib`): builds the flows of the linuxkpi shim with
the unmodified `drm_modeset_lock.c` and the cases in `compat/linuxkpi/flowtest`, runs every case in its own process and
breaks one rule per mutant in a copy of the shim; some case has to fail then.

Counter-proofs cover: a flush that runs every queue (the HP hang), items on the caller's stack, a mutex that does not
block, cycle detection, resuming parked flows, ww wait-die and its fault, ordered queues, dropped items,
`cancel_work_sync`, interrupt threads, `free_irq` and the drain at the end of a module call.
