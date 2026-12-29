# fetchcut

A cut-off download must never exit 0 (`kernel/app/fetch.fi`, `kernel/user/wget.fi`; verdict for both in `lib/httpget/httpframe.fi`).

- `run.sh`: builds `fetch` and `wget` for the host, runs them against `server.py`, then repeats with a mutant that ignores the cut mark.
- `server.py`: HTTP and HTTPS bodies framed by length, chunks or close, ended cleanly or cut off.

Big bodies and resume over a real kernel: `tools/bigfetch`.
