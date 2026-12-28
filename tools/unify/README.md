# tools/unify — "one way per job" ratchet

Counts code that bypasses the one central system. For UI the central system is fUi
(`firn/lib/fui`); every osum UI layer (uikit, uitheme, fuiscene, fuiapp, fuied, fuib,
bridgegui, kernel/ui) is legacy and counts here. Target of every metric is 0; numbers may only shrink.

- `areas.py` — the registry: one row per metric (area, key, kind, paths, regex, planted sample).
  A new metric is a new row, never a special case in `count.py`.
- `count.py` — table (default), `--json`, `--check` (baseline), `--update` (lowers only), `--selftest`.
- `count.py --diff BASE` — only the lines a branch adds, for rows with a `guard` text (clicks on a fixed position, long waits
  without a reason).  `tools/qa/gates.sh --run` calls it first and stops the branch with that text.
- `baseline.json` — current limits. After a cleanup run `python3 -I tools/unify/count.py --update`
  and commit the lower numbers (the gate prints `STALE` until then).
- `run.sh` — gate `unify` (quick, host, ~5 s): check + one counter-proof per row + a grown-metric proof.

Related ratchets that already own their topic (not duplicated here): `tools/palette` (colour
literals per file in kernel/user), `tools/uicheck` (raw draw calls), `tools/audit` (files > 400
lines, duplicate bodies, settings stores, ad-hoc boot words, folders without README),
`tools/english` (German in code), `tools/layers` (import layers), `tools/iconreg` (app icons), `tools/symbols` (symbol drawing
ways outside fUi ds_icons).
Plan and numbers: `reports/20261209_einheitlichkeit.md` in the project knowledge base.
