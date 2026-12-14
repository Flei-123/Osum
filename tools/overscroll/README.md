# tools/overscroll

Host gate for the edge effect of scroll areas: sub-pixel touchpad scroll, rubber band, spring-back.

- Physics live in the Firn toolchain (`lib/fui/viewport.fi`): band capped at 5 % of the view and 40 px with strong resistance, spring critically damped (no swing past the edge, rest in ~200 ms). Tuning constants: `VP_BAND_*`, `VP_RUBBER_C`, `VP_OVER_K/C`.
- Only touchpad / touch pans (`viewport_drag`) stretch the band. Discrete wheel notches never do (`fsrun.fi` `host_set_overscroll(false)`, tables/editors via `rowscroll.rs_wheel_px`).
- `oracle.fi`: measures band cap, no overshoot, time to rest, wheel without band.
- `run.sh`: builds the oracle, greps the wiring in `kernel/user/fuiscene/`, counter-proof mutants (wheel bounce on, no SCROLL_END release, old physics constants).
- Related gates: `rowscroll`, `hostscroll`.
