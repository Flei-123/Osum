# kernel/user/bstore

Content-addressed backup store (`bstore`). `kernel/user/bstore.fi` is the facade: design notes (H1..H7),
the export block, thin forwarders and the counters; the bodies live here. Callers keep importing `bstore`
(`backup.fi`, `explorer/expwork.fi`, `explorer/expnav.fi`).

- `bsclass`: which paths are ordinary data, secrets (sealed under the master password only) or never travel.
- `bsbase`: constants, all shared state, path/pack helpers.
- `bsindex`: chunk index (open addressing, load/flush).
- `bswalk`: source tree walk, orphan carry-over.
- `bsemit`: snapshot entry writers (dirs, files, chunking).
- `bspour`: snapshot line parser, restore output, publish.
- `bslock`: store header, password unlock/relock.
- `bssave`, `bsrestore`, `bsverify`: the `save`, `list`/`restore`/`get`, `verify` commands.
- `bssnaps`: snapshot/entry iterators for browsers.

Gates: `bstorestream`, `recover`, `vault`, `bsecrets`.
