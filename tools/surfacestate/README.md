# tools/surfacestate

Gate `surfacestate`: every state of an interactive surface (card, tile, button body) keeps the SAME rounded shape.

Boss finding (Surface, build 8995): hovering a task manager tile or notification card changed only the corner rounding, the
body did not get lighter; a selected tile was an almost white block with a pink double rim. Cause: rest, hover, selected and
focus were painted by different functions with different radii. Fix: `kernel/user/fuiscene/fssurface.fi` is the one painter
(`paint` = body + selected tint + rim + hover/pressed wash, `state_layer`, `focus_ring`); tiles, buttons and links call it.

- `run.sh [<keep-dir>]`: boots the task manager (Performance page) at 100 %, 150 % (Surface EDID), 200 % dark and 100 % light,
  plus a counter-proof tree with five broken painters, walks the states and checks the pictures.
- `check.py <dir> <scale> <dark|light> <radius> <width> <col_out> <col_in> <y0> <y1>`: per picture and tile no pixel outside or ground
  inside the ideal arc; hover/pressed shift the body towards the text colour; selected is a tint (R-G gain, no block) with
  one equal rim on all sides inside the arc band; focus ring on every side, concentric. `--selftest` proves the measures.
- `measure.py`: tile finder and pixel metrics. `selftest.py`: synthetic tiles.

Code under test: `kernel/user/fuiscene/{fssurface,fsdraw}.fi`. Related: `tools/cornerring` (window rim, card ring),
`tools/cornerink` (no ink outside tile and table shapes).
