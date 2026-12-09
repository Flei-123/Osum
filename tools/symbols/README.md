# tools/symbols

Ratchet for the one symbol system: every symbol is drawn by fUi
(`fui.ds_icons` / `fui.ds_symbol` in firn `lib/fui`, see its README).

- `ways.tsv` — registry of known non-fUi drawing ways (icon font, svgdoc
  builder, hand-drawn discs, app symbols) as regexes.
- `known.txt` — baseline: files that still use one of them. Only shrink it.
- `count.sh` — scans every `.fi` under `kernel/` and `lib/` recursively;
  red on a new file or a higher count, `--strict` red on any (target 0),
  `--list` shows way + file.
- `run.sh` — gate `symbols` (quick tier): tree check plus counter-probes
  (wlanglyph.fi, deep-folder disc16, svgdoc builder, clean fUi user).
