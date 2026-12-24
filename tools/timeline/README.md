# tools/timeline

Host prototypes behind `docs/TIMELINE.md` (r2027). They compare storage formats and prove two mechanisms: a jump that survives a
kill at every step, and a WASM app that continues identically after a jump. Nothing here ships and nothing here runs in OrientOS.

- `run.sh`: the gate (about 20 s, Node, no VM): crash test, then the WASM check if the Firn repo's `notebook.wasm` is there.
- `files_bench.mjs <empty dir> [name prefix]`: replays the assumed hour of work against every approach. Takes minutes and up to
  2 GiB in the work directory, so it is not part of the gate.
- `crash_test.mjs <empty dir>`: SIGKILL at every step of a jump, torn appends, a flipped bit.
- `wasm_bench.mjs <app.wasm>... --font=<ttf>`: snapshot, jump, same input, same frames; sizes and times.
- `workload.mjs` (the hour of work), `coalesce.mjs` (capture frequency), `chunker.mjs`, `segment_log.mjs` (record log),
  `stores.mjs` (the approaches), `jump.mjs` (the restartable jump), `wasm_app.mjs` (headless app with reachable state).

Needs Node 18 or newer. r2028 replaces the file part with the Firn implementation and its QEMU gate; delete the prototype then.
