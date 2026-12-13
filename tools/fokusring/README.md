# tools/fokusring

Gate `fokusring`: focus look of the Editor text field (fUi list widget with the custom `fuiscene.fsdraw.draw_ed` paint).
Focus-visible only: a mouse click shows the caret but no ring; a navigation key (here Left) shows a 2 point accent ring on
the field border. At 150 % the old paint left coloured pixels of the generic list ring at the field corners (the ring
radius differed from the plate radius).

- `run.sh`: boots `tools/design/eh6.sh` at 100 % dark, 150 % dark (Surface EDID) and 200 % light, plus two counter-proof
  trees at 150 % (old plate radius; ring shown after a click). Run: `bash tools/fokusring/run.sh [<keep-dir>]`.
- `check.py`: measures the field box from the pictures and counts coloured pixels at the corners / along the top edge.

Code under test: `kernel/user/fuiscene/{fsdraw,fsfocus}.fi`, `kernel/user/fuied/fewidget.fi`.
