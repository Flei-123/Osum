# kernel/user/fuiscene/page

A window built the way the fUi examples are: elements with class names, one stylesheet, frosted glass behind it. A program
calls `fuiscene.use_page(SHEET, drag_key)` once after `open`; from then on its build function makes elements instead of the
painted widgets.

- `pageel.fi` the elements (`box`, `text`, `svg`, `button`, `entry`, `meter`); the parent is named, a key makes a node clickable
- `pagerows.fi` long lists: only the visible rows are elements, selection, keys, drag and drop stay those of the table slots;
  `pagelist.fi` knows where the built rows stand (hit tests), `pagepos.fi` where their words do (reports)
- `pageplate.fi` the glass plate behind a group of controls or of list rows (rows added one after the other share one)
- `pagesheet.fi` palette of the theme (`dark.fss`, `light.fss`) + `glass.fss` (header, tabs, tools, sidebar, rows, footer) + the
  program's own sheet, read again when the theme changes
- `pageglass.fi` tells the window server what `.window`, `.header` and `.caption` say: blur, corner, caption buttons
  (`kernel/ui/wm/wmwinglass.fi`)
- `pagecolor.fi` turns colours into the channel order of the canvas; a drawn sign with colours goes through `markup`
- `pageframe.fi` hooks the page into `fsrun.rebuild` / `fsrun.paint`; `pagekeep.fi` keeps the words of one build

Look and measures belong into the sheets, never into the program. Without transparency `--pane` is the solid colour.

The task bar takes its glass from the same sheets (rules `.dock`, `.dock-gloss`; `kernel/user/taskbar/tblook.fi`):
`pagesheet.load` reads them without making the bar window a page, which would put a header above its nodes. A sheet
holds at most 32 variables (fui), so those rules carry their colours themselves.

Users: `kernel/user/explorer/page`, `kernel/user/settings/page`. Gates: `tools/explorerdesign`, `tools/explorerglass`.
