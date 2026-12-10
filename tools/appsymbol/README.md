# appsymbol

Static gate: every `fuiscene.set_app(<id>)` in `kernel/user` must name a bundle
(`assets/apps/<id>.osp` or `pakete/<id>/`) that ships a symbol, otherwise the
taskbar/title bar/Alt+Tab fall back to the letter tile (`wmd_chcap.ch_icon_letter`).

- Run: `python3 tools/appsymbol/check.py` (exit 1 on new offenders or stale `known.txt` lines).
- `known.txt`: current offenders (demos, login/lock screens, calc, storage, ...); only remove lines.
