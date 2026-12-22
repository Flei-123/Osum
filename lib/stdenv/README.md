# lib/stdenv

The standard process environment.

- `stdenv.fi`: the only definition of the standard `PATH` (`/usr/local/bin:/usr/bin:/bin`, plus `~/.local/bin`
  in front for a known user). Used by the kernel (`kernel/ldr/execenv.fi`) and by user programs.
- `pathlist.fi`: walking the entries of a `PATH` value (pure string logic).

User programs start commands by name through `kernel/user/cmdsearch.fi`; never prefix a directory by hand
(ratchet: `tools/stdenv/run.sh`).
