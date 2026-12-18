# tools/cornerink

Gate `cornerink`: no pixel outside the rounded shape of an element. The task manager's KPI tiles (panel radius) and process
table (field radius) are measured from screenshots at 100 / 150 / 200 %, dark and light, with the Surface's red accent. Cause
it guards: a custom painter drew its plate with another radius than the node style, so the generic plate/ring under it
(grey border, hover fill, accent focus ring) showed at the corners. Fix: `fuiscene/fsshape.fi` (`adopt_panel`, `adopt_field`).

- `run.sh`: boots `tools/design/eh6.sh` per case plus a counter-proof tree (tile rim with half the plate radius, must go red).
  Run: `bash tools/cornerink/run.sh [<keep-dir>]`.
- `check.py`: finds top edges in the picture, measures the side borders and counts non-ground pixels outside the arc.

Code under test: `kernel/user/fuiscene/{fsshape,fsdraw}.fi`.
