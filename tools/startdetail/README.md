# tools/startdetail

QEMU gate of the start menu detail panel (`kernel/user/launcher/lndetail.fi`): the panel right of the result list shows the
row under the list cursor (kind, actions from its provider) and follows arrow keys. A mutant launcher that never calls
`lndetail.follow()` must fail it. Run: `/root/jarvis/bin/heavy bash tools/startdetail/run.sh` (`STARTDETAIL_SHOTS=<dir>` keeps the pictures).
Gate row: `startdetail` in `tools/qa/gates.tsv`.
