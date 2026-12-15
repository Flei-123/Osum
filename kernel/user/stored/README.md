# kernel/user/stored

Helpers of `/bin/stored` (the store service, `kernel/user/stored.fi`).

- `jobqueue`: FIFO of install/update/remove jobs that wait while one worker runs (shown as "Pending" in the window).

- `stwasm`: install-time AOT for WASM bundles (`precompile` runs `/bin/wasmhost --precompile --bundle=<dir>`, `cleanup` runs `/bin/wasmhost --cleanup --bundle=<dir>`); no-op without `app.wasm` or `/bin/wasmhost`.

Callers: `stored.fi` (`enqueue`, `start_next`, `do_status`). Gate: `store` (part `bus`, section A-QUEUE).
