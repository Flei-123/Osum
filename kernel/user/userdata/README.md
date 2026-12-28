# userdata
Where a person's own files live, and the one-time move of old data out of system folders.

- `udpath.fi` – the only way to name a file in `$HOME/config` (contacts, calendar, recent files, mail account) or
  in `$HOME` (trash). Root programs acting for the session resolve to the session's person.
- `udmigrate.fi` – run by `glogin` as root at sign-in; copies, reads back, then removes the old file.

Gate: `tools/userdata/run.sh` (no refusal in normal use as uid 1000, migration, PIN attack).
