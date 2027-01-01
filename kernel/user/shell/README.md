# kernel/user/shell

The POSIX shell behind `kernel/user/sh.fi` (`/bin/sh`).

- Reading: `lex`, `scan`, `parse`, `compound`, `node`.
- Expanding: `expand`, `dollar`, `cmdsub`, `arith`, `split`, `pattern`, `glob`.
- Running: `run`, `exec`, `simple`, `redir`, `launch`, `funcs`, `jobs`, `traps`, `state`, `vars`.
- Builtins: `builtins` (registry), `flow`, `varcmds`, `syscmds`, `testcmd`, `printf`, `clipcmd`.
- Console: `interactive`, `edit`.  Basics: `mem`, `str`, `sys`.

Known gaps: `trap` catches EXIT only (signals can be ignored or reset), no aliases, no `echo` builtin, at most 253 positional parameters
(`/bin/echo` does not read escapes), at most 253 positional parameters.

Gates: `tools/posixsh/`, `tools/userland/`, `tools/oshpipes/`.
