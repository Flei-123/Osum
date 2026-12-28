# tools/pkginv

`plan.tsv` is the one program list: which programs the delivered image keeps, which come from the Store and which
apps the Store updates. Columns: program, kind (core/system/base/package/dev), state (keep/store/plan/done), reason,
start menu bundle (only if it has one).

- `plan.py` reads it for `tools/usbimg/build.sh`, `tools/store/gen-storelist.sh` and the gate `stdapps`.
- `bundles.sh` lists the app bundles of a built image.
- `table.py` renders `docs/packages.md`.
