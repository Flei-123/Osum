# kernel/user/shvar

State of the native shell that outlives one command. Only caller: `kernel/user/sh.fi`.

- `varstore.fi`: shell variables and which of them are exported.
- `session.fi`: imports the inherited environment and fills in `HOME`/`PATH`.
- `posargs.fi`: positional parameters (`$1`, `"$@"`, `shift`).

Gates: `tools/stdenv/run.sh`, `tools/oshpipes/run.sh`.
