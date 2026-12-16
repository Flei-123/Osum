# taskbar/paint

Per-item painters of the task bar. `tbbarpass` (driven by the scene nodes) draws the frame (`tbpframe`) and
calls one painter per item:

| module | item kind |
|---|---|
| `tbpframe` | band frame: clip, background, border (only owner of `uidraw.clip_set` besides `tbphint`) |
| `tbpstart` | start button (+ `trace` line after the band is pushed) |
| `tbpnav` | task view button, tray chevron |
| `tbppins` | pinned app buttons |
| `tbprun` | running app buttons (grouping, minimise rects) |
| `tbpfield` | tray group capsule and tray fields (text, clock badge) |
| `tbpglyph` | status glyphs of the tray fields: battery, sound, mic via `netsym/statussym` (fUi `ds_symbol`), network |
| `tbpplug` | plugin text boards |
| `tbphint` | hover hint plate |
| `tbpnet` | Wi-Fi / network glyph drawing and level sampling (used by `tbpglyph`, `tbsplug`) |
| `tbptrace` | shared `taskbar: pill` trace line |

Rules: painters never import `tbbandpaint` (it imports them); every serial trace
string lives next to the code that prints it. The painters write into the retained bar buffer
(`bar_r`, borrowed through `hosthead.surf_borrow`); `bar_overlay` copies it into the scene canvas.

Hover and pressed come from the node being painted (`tbbarstate.hot/down`), never from the mouse position. A partial pass clips every painter to the damage span (`tbpframe.band_clip`).

Z-order is the node order of `tbbarnode.bar_build`: frame (+ tray group capsule), the `bar_item` nodes in layout order (each calls its painter through `tbbarpass.paint_item`), then the overlay nodes: motion ghosts, hover plate. Group dashes are drawn by the pin / app painter right after its pill (they read the pill geometry).

Caller: `taskbar/tbbarpass.fi`. Gates: `win11bar`, `barscene`, `barpop`, `barctx`,
`taskpreview`, `svgicons`, `look`, `design`, `desktop` (pixel-identical move).
