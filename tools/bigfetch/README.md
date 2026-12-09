# tools/bigfetch

Gate `bigfetch` for `/bin/fetch` (`kernel/app/fetch.fi`, `lib/httpget/`): large TLS downloads
in a QEMU guest, against the local test server `server.py`.

- `run.sh`: phase 2 = SIZE_MIB over `/plain` and `/chunked` with a probe next to it
  (`stall.py` measures the longest stall); phase 3 (`CUT=1`, default) = `/cut` drops the
  connection halfway -> fetch must print `fetch: incomplete` + `resume_at`, exit 4, and
  `fetch -b <resume_at>` must finish the file with the server sha256 (r1397).
- Counter-proof: `FETCH_SRC=<old fetch.fi> LABEL=old bash tools/bigfetch/run.sh` -> phase 3 red.
- Heavy: run through `/root/jarvis/bin/heavy`.
