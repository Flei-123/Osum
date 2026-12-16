# lib/fui/painter — fUi painter modules

Purpose: the immediate-mode text/shape painter, split out of `lib/fui/painter.fi`
by responsibility. Pure move, no behaviour change. Import order = layer order.

| Module | Responsibility |
|---|---|
| `ptbase` | structs (`Painter`, `TextRun`, `BgSlot`), constants, backend slots |
| `ptstate` | painter state setters/getters, fallback fonts, weight faces |
| `ptclip` | clear/fill, path and clip rows, raster windows |
| `ptcache` | background cache, round rings, radial helpers |
| `ptgrad` | gradient and radial rectangles, colour mixing |
| `ptrun` | rounded rectangles, text-run settings |
| `ptglyph` | advances, line trimming, glyph into raster |
| `ptlcd` | emoji, LCD sub-pixel text, bidi tables |
| `ptbidi` | painter init/free, bidi buffers and preparation |
| `ptfit` | run width/fit, bidi line layout, caret |
| `ptmeasure` | hit tests, selection, `Measure`, masks |
| `ptglyphrun` | glyph line/run painting |
| `ptpaint` | `paint_run` variants (plain, GPU, kept) |
| `ptline` | run lines, ellipsis, wrapped text |
| `pttext` | `text` convenience entry |

Entry point: `lib/fui/painter.fi` keeps the export block, one-line wrappers and
`type` aliases for the structs (the toolchain's `fui/render.fi` and
`fui/scene.fi` name `painter.Painter`).

Gates: `tools/fonthint` (painter test), `tools/uicheck`, `tools/overscroll`,
desktop/ui gates via `lib/fui/*` in `tools/qa/gates.tsv`. Plan and map:
`tools/structure/plans/painter_*`.
