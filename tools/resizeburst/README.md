# tools/resizeburst

Gate `resizeburst` (roadmap r1787): window edge drags must not resize on every pointer move.

- `run.sh` boots the desktop once (`tools/design/audit.sh`) and plays `script.txt` (four back-to-back 1-pixel move bursts).
- `check.py` reads the serial log: final sizes of the four drags, no `wm: zieh k=` line, counters `req`/`app`/`unl` of the
  `wm: gezogen` line (queued targets, applied resizes, applies outside the compose lock).
- Code under test: `kernel/ui/wm/wmresize.fi` (queue + once-per-frame apply), `wmcompose.compose_frame`, `wminput.on_mouse_btn`.
- Counter-proof: run on an old main (no counters, per-move serial lines) -- must be red.
