# lib/transfer — Reusable File Transfer Job State & Formatting

Purpose: pure, OS-independent transfer progress model and locale-aware number/rate/ETA
formatting shared by Explorer (`kernel/user/explorer/exptransfer.fi`), the chunked file job
runner (`kernel/user/filejob.fi`), and future apps (Store, Backup, WASM Explorer).

## Modules
- `jobstate.fi` — multi-job queue (`MAX_JOBS = 4`), pause/resume/cancel state machine,
  totals/progress updates, and monotonic permille progress tracking (`0..1000`).
- `metrics.fi` — 56-sample throughput ring buffer, 70/30 EMA smoothing, ETA calculation,
  normalized graph point export (`0..1000`), and deterministic demo seeding.
- `format.fi` — locale-aware formatting for grouped counts, rounded byte sizes,
  throughput (`MB/s` or `items/s`), ETA strings, and remaining item summaries.

## Tests
- Host unit tests: `tools/exptransfer/test_job.fi` (invoked by `tools/exptransfer/run.sh`).
