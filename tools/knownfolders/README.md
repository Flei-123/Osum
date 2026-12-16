# tools/knownfolders — user folders gate

Purpose: checks `kernel/user/knownfolders.fi`, the single place that knows the per-account folders
(`<home>/Desktop, Downloads, Documents, Pictures, Music, Videos, Pictures/Screenshots, Pictures/Camera`;
accounts without a usable home fall back to `/data`). Users: Explorer places pane + Start page
(`kernel/user/exporte.fi`), Snip (`snip.fi`, `snipsave.fi`), Camera (`camera/camsave.fi`), Firefox download pref (`xfxrun.fi`).

- Entry point: `/root/jarvis/bin/heavy bash tools/knownfolders/run.sh`; gate name `knownfolders` (tools/qa/gates.tsv).
- Related gates: `snipt` (screenshot path), `explorer4`, `k15`.
