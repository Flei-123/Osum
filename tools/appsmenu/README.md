# tools/appsmenu — what every package is to the user

One INFO field decides where a package shows up: `role=app|system|handler|runtime` (docs/manifest-v2.md).
Only `app` is listed in the start grid and the search (`kernel/user/appdir.fi`, `listed`).

- `roles.py` — reads every manifest source (assets/apps, pakete, tools/loader/apps.tab column 8,
  tools/foreignapps/runtimes.tsv, `manifestless.tsv`) and checks them against the Store tables in
  `lib/store/sysclass.fi`. Also used by `tools/storecat/check.py`.
- `roles.tsv` — the expected role of every package with its reason; a new package must be added here on purpose.
- `manifestless.tsv` — foreign payloads that have no INFO in this repo.
- `run.sh` — the gate `appsmenu` (host only, a few seconds, 6 counter-proofs).

Package INFO of `apps.tab` rows is written by `tools/loader/mkinfo.py` only (`tools/loader/pakete.sh` calls it).
