# kernel/user/fuied — multi-line text area modules

Purpose: the text area model and painter behind `fuiscene.editor`, split out of
`kernel/user/fuied.fi` by responsibility. Pure move, no behaviour change; `fuied.fi`
keeps the export block and one-line wrappers so importers (nedit, notepad, svcedit,
fuiscene host) stay unchanged. Import order = layer order.

| Module | Responsibility |
|---|---|
| `febase` | constants, field indexes, shared tables |
| `feline` | line storage, field accessors, caret movement |
| `fecore` | syntax highlighting, words, selection |
| `feops` | editing operations: insert, delete, clipboard, key handling |
| `fewidget` | widget glue: new/size/paint/pointer handling |
| `feview` | viewport accessors (lines, rows, top) |

Entry point: `kernel/user/fuied.fi`. Gates: `editlines`, `rowscroll`, `uicheck` ratchet, `palette` ratchet.
