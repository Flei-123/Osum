# kernel/user/taskmgr — task manager modules

Purpose: the task manager program, split out of `kernel/user/taskmgr.fi` by
responsibility. Pure move, no behaviour change. Import order = layer order.

| Module | Responsibility |
|---|---|
| `tkbase` | constants and shared state (slots, selection, text buffers) |
| `tkutil` | text helpers, `/proc` sampling readers, sort keys |
| `tkhead` | header/KPI build, process titles and icons |
| `tkfamily` | process families: grouping, naming, leader, view build |
| `tkgroup` | collapsible groups: selected row (process or group), fold keys, End task for a whole group, list accessibility text |
| `tkrows` | sampling, table rows, row lookup |
| `tkkpi` | selection, history ring, KPI tiles, graph helpers, navigation args |
| `tkgpu` | GPU page texts: adapter name, memory label/value, frame rate, explanation line |
| `tkstats` | performance stats, graphs, meters, per-core drawing |
| `tkdetail` | detail drawing, load readers |
| `tkreport` | page reports (service/net/history/startup) |
| `tkbuild` | page build, command row, details, startup toggle |
| `tkctx` | context menu, priority toggle, ask dialog, kill |

Entry point: `kernel/user/taskmgr.fi` (`u_start`, `main`, window/event loop).
It imports the flat helper modules `tm*.fi` in `kernel/user/` as before.

Gates: `tmgroup` (row view model, host), `tmgpu` (GPU page model), `taskmgr2`, `tmflick`, `symbakes`, `appclean`, `appicon`, `pinaudit`,
`i18naudit` (`tools/qa/gates.tsv`, `areas=ui`). Plan and map:
`tools/structure/plans/taskmgr_*`.

Symbols (row kinds, page navigation, End task) are fUi glyphs built by `kernel/user/dsword.fi`.
