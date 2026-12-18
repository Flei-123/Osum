# tools/gripzone

Gate `gripzone`: where a window can be resized by its edges.

- `run.sh` compiles `kernel/ui/wm/wmgripgeom.fi` for the kernel profile, runs `oracle.fi` and three mutant controls (strip removed,
  old inside zone, corner L-zone removed) that must turn the oracle red, and checks the wiring (`wmgate.hit`, `wmcursor`, `wminput`).
- `oracle.fi` is the hit-test table: a point just inside the window edge is content, just outside is resize, corners are diagonal
  L zones, frameless windows have no drawn frame to grab, 150 / 200 % scaling, tiny windows.
- Not covered (needs a booted window manager / device): the maximized / snapped / fullscreen / tiled exclusion, the screen-edge
  clip and the real cursor shape; see `kernel/ui/wm/wmgrip.fi`.
