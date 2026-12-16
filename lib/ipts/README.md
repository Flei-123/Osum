# lib/ipts — Microsoft IPTS heatmap -> finger contacts (no hardware access of its own)

On a Surface touchscreen the panel does not send finished contacts: in multi-touch mode it sends a
capacitive heatmap (64x44 cells on the Surface Laptop 4) and the host finds the fingers, like
linux-surface/iptsd does in user space. This library does that for the `intelthc` store module and for
the host oracle. It only touches the memory it is given; integer math only.

| File | Job |
|---|---|
| `iptsframe.fi` | walks the nested HID frames of a touch data report into a table of payload slices (report frames, heatmap frame, metadata frame) |
| `iptsheat.fi` | dimensions report (0x03), heatmap data (0x25) or heatmap HID frame (0x01) and the metadata feature report -> signal grid 0..255 (touch up), axis inversion flags |
| `iptsdetect.fi` | signal grid -> contacts: neutral level, activation/deactivation threshold, split of touching fingers, weighted centroid (1/256 cell), area, span, peak, palm flag |
| `iptstrack.fi` | contacts -> stable slots 0..9 (greedy nearest match, lift after 2 missing frames, sticky palm, palm zone) -> records `{slot, x, y, flags}` with x/y in 0..65535 and the drvinput flag bits |
| `iptssim.fi` | synthetic 64x44 heatmap reports (cone fingertips) for the QEMU sim of the module |

## Detection steps (`iptsdetect.detect`)

1. neutral = most common signal value of the grid (iptsd "Neutral = mode"); lowest value on a tie.
2. A cell belongs to a contact when it is at least `neutral + DEACTIVATION` (20); a contact needs a local
   maximum of at least `neutral + ACTIVATION` (24) (iptsd defaults).
3. Every local maximum seeds a region (each cell follows its highest neighbour; plateaus: lower index wins).
   Two regions whose saddle lies at most `MERGE_DEPTH` (20) below the lower peak are merged, so one fat
   finger stays one contact and two fingers side by side stay two.
4. Weights are `signal - (neutral + DEACTIVATION) + 1`; centroid = weighted mean in 1/256 cell, cell centre =
   column/row index. `area < MIN_AREA` (2) is noise; `area >= PALM_AREA` (36) or `span >= PALM_SPAN` (8) is a palm.

Not done: the gaussian fit of iptsd (orientation, ellipse size), pen/finger arbitration, panel rotation
other than the axis inversion from the metadata report, edge correction of centroids (a finger on the
outermost row/column is pulled inward by the clipped blob).

## Tracking (`iptstrack.update`)

Contact -> slot by the closest pair within `MATCH_DIST` (3 cells); an unmatched slot survives `LIFT_GRACE`
(1) frames at its last position, then reports one record with the tip flag clear and becomes free in the
next frame (a lift and a new touch never share a slot inside one frame: drvinput keeps one state per slot).
A new contact within `PALM_ZONE` (8 cells) of a palm slot is flagged palm; palm flags stay until the lift.
The flag bits and `MAX_SLOTS` equal `kernel/bus/drvinput.fi` (the gate compares them); the kernel does the
rest (`lib/touchev` tracker, `lib/touchgest/direct.fi`: tap = click, drag, two-finger scroll, pinch).

Callers: `module/store/thcmod/fingers.fi` (signed store package `intelthc`, built by `tools/thc/build.sh`);
`lib/thc/thcipts.fi` uses `iptsframe`. Tests: `bash tools/ipts/run.sh` (host only, seconds + mutants) and
`bash tools/thc/run.sh` (QEMU sim). Formats: linux-surface/iptsd `src/ipts/protocol/*`, `src/ipts/parser.hpp`.
