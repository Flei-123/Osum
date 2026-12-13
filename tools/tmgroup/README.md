# tools/tmgroup

Host gate `tmgroup` for the task manager row view (`kernel/user/tmview.fi`): a process family is collapsed by default and is ONE
selectable row (not a head row) with a fold arrow; children are indented one level deeper; the fold state survives a rebuild.
`model.fi` is the oracle, `run.sh` runs four mutants that must turn it red.

Screen-level look (QEMU, manual): `heavy bash tools/design/eh6.sh OUT accel=kvm tafel=nein res=1920x1080 drehbuch=tools/tmgroup/shot.txt`
(`shot.txt` starts four `sleep` processes so a group exists, then folds, sorts and ends the group). Callers: `tools/qa/gates.sh` (`tmgroup`). Related: `kernel/user/taskmgr/tkgroup.fi`,
`kernel/user/fuiscene/fsdraw.fi` (`paint_fold_arrow`).
