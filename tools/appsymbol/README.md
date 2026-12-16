# appsymbol

Static gate: every `fuiscene.set_app(<id>)` in `kernel/user` must name a bundle
(`assets/apps/<id>.osp` or `pakete/<id>/`) or an appreg registry row (`tools/svg/apps.tsv`, `tools/appreg/alias.tsv`) that ships a symbol, otherwise the
taskbar/title bar/Alt+Tab fall back to the letter tile (`wmd_chcap.ch_icon_letter`).

- Run: `bash tools/appsymbol/run.sh` (gate `appsymbol` in tools/qa/gates.tsv) or `python3 tools/appsymbol/check.py` (exit 1 on new offenders or stale `known.txt` lines).
- `known.txt`: current offenders (demos, login/lock screens, calc, storage, ...); only remove lines.
