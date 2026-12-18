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
- Flat surfaces (`flat.sh`, sourced by `run.sh`; `flatcheck.py`, `flatmeasure.py`, `flatselftest.py`): the Settings window at 100 % and
  200 %, dark and light. Sidebar entries (no body at rest, so every state is judged against the `rest2` picture) keep one arc in
  hover / pressed / selected / selected+hover: no changed pixel outside the ideal arc (`corner-ink`), none unchanged inside
  (`corner-hole`), hover/pressed move towards the text colour (`hover-brightness`, `pressed-brightness`), selected is a tint with
  an accent rim inside the arc band (`selected-tint`, `selected-rim`). The search field (painted by the fUi library, no source
  mutant possible) is checked for ink outside its rounded shape on hover (`field-ink`) and an accent focus line inside it
  (`field-focus`); `flatmutate.py` doctors the pictures of a good run to prove both claims go red.
- The same static ratchet that forbids a second state painter outside fuiscene lives in `tools/uiaudit/statecolor.py`.

Code under test: `kernel/user/fuiscene/{fssurface,fsdraw}.fi`, the callers of `fuiscene.surface_flat` / `surface_body` (qs, qspower, qsfoot, qsnet, taskthumb, navview, store, settings). Related: `tools/cornerring` (window rim, card ring),
`tools/cornerink` (no ink outside tile and table shapes).
