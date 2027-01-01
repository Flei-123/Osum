# kernel/user/cliphist

Parts of the clipboard history popup (`kernel/user/cliphist.fi`, Win+V):

- `clipitems`: the rows read from the bus ring.
- `clipthumb`: picture previews, decoded after the first paint.
- `cliptile`: painting one tile.

Gate: `tools/cliphist/run.sh`.
