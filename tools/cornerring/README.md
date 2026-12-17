# cornerring

Gate `cornerring`: the window frame rim, the notification card focus ring and the card hover follow ONE rounded arc.

Findings it guards (Surface, accent red): with Tab the first notification card showed pink pixels only at its four corners, and the
terminal's 1 px frame rim had a step at the bottom corners.
- Card: the card is a custom-painted `canvas2` node. The generic widget paint (hover fill, focus ring) sat under the plate with the
  BUTTON radius (4), the plate has the PANEL radius (8), so only the corner pixels of the generic ring peeked out. Now
  `fuiscene.canvas2_panel` adopts the panel radius (`fuiscene/fsshape.fi`) and draws the focus ring above the plate.
- Window: the compositor cut the client content with the OUTER radius, shifted by the border width. The content is now cut by the
  INNER arc (radius - border), concentric with the frame arc, with coverage pixels (`kernel/ui/wm/wmchrome.fi`, mirrored in
  `kernel/user/wmd/wmd_cycle.fi` so `wmd` keeps judging 0 differences against the kernel).

- `run.sh [<keep-dir>]`: two VM runs through `heavy` (real tree, mutant tree with the old corner code), then `check.py` on both.
- `scene.txt`: terminal window, two notifications, open the notification center, hover a card, Tab to the first card.
- `check.py <dir>`: rim width along the arc, mirror symmetry of the window corners, accent ring on all card edges, no pixel outside
  the arc, only blends of ground / fill / rim / accent in the corners; `--selftest` proves the rim measure on synthetic arcs.
- `crops.py`: four-corner magnified montage (evidence pictures).

Related: `tools/aacorner` (popup corners), `tools/cornerink` (tile corners), `tools/comp/chrome.sh` (wmd vs kernel chrome).
