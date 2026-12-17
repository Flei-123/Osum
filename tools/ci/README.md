# tools/ci

Purpose: the mandatory CI stage (test pyramid, Phase 0 of the architecture plan). Budget: 15 minutes.

- `quick.sh` — runs the quick stage through `tools/qa/gates.sh --only ... --run` (so `heavy`, red-check against
  `expected-red.txt` and the old-main counter run all apply). Exit 0 green, 1 NEW red, 3 green but over budget
  (`QUICK_BUDGET_SECS`, default 900). `--plan` shows the selection, `--list` / `--rest` print comma lists.
- `select.py` — picks the gates: pinned guards + smoke gates from `stages.tsv`, plus every host gate of
  `docs/gate-inventory.tsv` that is fast (median <= 120 s) and reliable (pass rate >= 80 %).
- `stages.tsv` — pinned guards and one smoke gate per profile. Profiles without an image build yet (server, mobile,
  embedded) are `planned` rows; fill in the gate when `profiles/<name>.toml` exists.

Rest stage (nightly): `NIGHTLY_ONLY="$(bash tools/ci/quick.sh --rest)" bash tools/qa/nightly.sh` runs every gate that is
not in the quick stage. The default nightly timer still runs only the `nightly` tier.

Inventory data comes from `python3 tools/qa/inventory.py` (see `docs/GATE-INVENTORY.md`). Regenerate it from time to time:
slow or flaky gates then drop out of the quick stage, new reliable ones join.

Measured 17.12.2026 (idle server, 65 gates): 395 s wall, 0 NEW red. Four selected gates were red on main already and
are not in `expected-red.txt`: productboot (counter-proof "stubbed kernel still gets interrupts", irq=115), netui, vaultlib,
appsymbol (`deskicons`). Test: gate `ci` (`tools/ci/run.sh`).
