# tools/layers

Import-graph gate: layer map, upward/forbidden imports, cycles, giant files, duplicate functions.

- `layers.tsv` layer order (lowest first: std, syslib, framework, uihost, uiscene, kernel, app), path-prefix rules (longest prefix wins) and `forbid` pairs for edges the rank order cannot express (ring-0 code importing ring-3 UI).
- `layers.py` (`check` / `update` / `report` / `dump` / `table`), `graph.py` (import graph), `findings.py` (giants, duplicates), `layermap.py` (rule loader), `baseline.json` (ratchet: only shrinks).
- UI stack: `lib/fui` (framework) < `uihost` (`fuiapp` host, `fuib`, `uitheme`, `uikit`) < `uiscene` (`fuiscene`) < apps; see `docs/ui-system.md` section "Layers".
- Entry point: `bash tools/layers/run.sh` (synthetic counter-proofs + the real tree). Gate name `layers`.
