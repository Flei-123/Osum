# tools/structure -- large-file splitting and layout tooling

Scripts that split oversized Firn modules, delete dead items, and prove the change altered nothing else.

| script | what |
|---|---|
| `split_plan.py`, `split_apply.py` | plan and apply a split of a module with an `export` block (`--wrap`) |
| `split_module.py` | split a module WITHOUT an export block and rewrite its importers (`split_module.py FILE IMPORT_PREFIX BASE_NAME NAME...`) |
| `rewrite_imports.py` | rewrite importers after a move |
| `fnproof.py` | proves a pure move: every top-level fn/static/const of the old file appears unchanged in the new files |
| `disdiff.py`, `progdis.sh` | disassembly diff proof for kernel files |
| `bigfiles.sh` | list files over the size limit |
| `deadscan.py` | list or delete top-level items nothing references (fixed point over kernel/ and lib/); `--keep` for constants tools compare by prefix; prove the deletion with `disdiff.py` |

Callers: workers doing `r13xx` splits (see skill `orientos-split-library-wrap`). Gates to rerun after a split: `layers`, `english`, and every gate that greps a split file by path.
