# taskbar/paint

Per-item painters of the task bar band. `tbpaint.paint_band` draws the frame and
calls one `paint(report)` per item kind, in z-order:

| module | item kind |
|---|---|
| `tbpstart` | start button (+ `trace` line after the band is pushed) |
| `tbpnav` | task view button, tray chevron |
| `tbppins` | pinned app buttons |
| `tbprun` | running app buttons (grouping, minimise rects) |
| `tbpfield` | tray group capsule and tray fields (text, clock badge) |
| `tbpglyph` | status glyphs of the tray fields (battery, sound, mic, network) |
| `tbpplug` | plugin text boards |
| `tbphint` | hover hint plate |
| `tbptrace` | shared `taskbar: pill` trace line |

Rules: painters never import `tbpaint` (it imports them); every serial trace
string lives next to the code that prints it. The band buffer stays the shared
target, `bar_push` copies it into the scene canvas.

Caller: `taskbar/tbpaint.fi`. Gates: `win11bar`, `barscene`, `barpop`, `barctx`,
`taskpreview`, `svgicons`, `look`, `design`, `desktop` (pixel-identical move).
