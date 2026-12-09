# taskbar/paint

Per-item painters of the task bar band. `tbbandpaint.paint_band` draws the frame (`tbpframe`) and
calls one `paint(report)` per item kind, in z-order:

| module | item kind |
|---|---|
| `tbpframe` | band frame: clip, background, border (only owner of `uidraw.clip_set` besides `tbphint`) |
| `tbpstart` | start button (+ `trace` line after the band is pushed) |
| `tbpnav` | task view button, tray chevron |
| `tbppins` | pinned app buttons |
| `tbprun` | running app buttons (grouping, minimise rects) |
| `tbpfield` | tray group capsule and tray fields (text, clock badge) |
| `tbpglyph` | status glyphs of the tray fields (battery, sound, mic, network) |
| `tbpplug` | plugin text boards |
| `tbphint` | hover hint plate |
| `tbpnet` | Wi-Fi / network glyph drawing and level sampling (used by `tbpglyph`, `tbsplug`) |
| `tbptrace` | shared `taskbar: pill` trace line |

Rules: painters never import `tbbandpaint` (it imports them); every serial trace
string lives next to the code that prints it. The band buffer stays the shared
target, `bar_push` copies it into the scene canvas.

Z-order is the call order: start, task view/chevron, pins (button, wait ghost, pill, dashes, badge), running apps,
motion ghosts, tray group + fields, plugin boards, hover plate. Only motion ghosts, group dashes and the hover plate
reach outside their own item rectangle, so a node-driven pass needs those three as overlay nodes after the items.

Caller: `taskbar/tbbandpaint.fi`. Gates: `win11bar`, `barscene`, `barpop`, `barctx`,
`taskpreview`, `svgicons`, `look`, `design`, `desktop` (pixel-identical move).
