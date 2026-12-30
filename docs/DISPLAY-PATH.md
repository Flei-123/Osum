# Display path of Linux apps (wayd -> window server -> scan-out)

Question (Boss, 18.12.2026): Firefox, Teams and other Linux apps feel sluggish and every frame goes through our display layer.
How many copies does a frame take, and what can be saved for ALL Wayland and X clients (X clients come through the host X server as
Wayland clients of `wayd`, `xremoted` only supervises it)?

## The path of one `wl_surface.commit` (measured, 18.12.2026)

```
client draws into a wl_shm pool (client memory)
  wl_surface.damage_buffer(x,y,w,h)  -> wd_surface.on_surface -> wl_damage.add (up to 4 rectangles)
  wl_surface.commit                  -> wd_surface.surface_commit -> paint_surface
      wl_damage.take_rects           -> rectangles clipped to the xdg geometry
      WM_BLIT (deferred, 1 per rect) -> sysguicomp.do_blit: copy 1  pool -> window buffer (rows, alpha cleared, under the compose lock)
      WM_BLIT (size 0, closing)      -> wm.compose: copy 2  window buffer -> back buffer (compose_rect, damage rectangle only)
      present (wmcompose.present_*)  -> copy 3  back buffer -> frame buffer / GPU back buffer (flush_rect or flip)
  wl_frame: frame callback after commit, released every 16 ms, held while the window is hidden
```

So a commit costs **3 pixel copies of the damaged rectangle** (pool -> window, window -> back buffer, back buffer -> screen) plus, before
18.12., a desktop fill and the paint of every window below under the rectangle (4-5 passes for a maximized window over the desktop).

`wl_surface.damage_buffer` was already used end to end before this round (one bounding box per surface, `wl_damage.fi`); what was not:
several rectangles, one compose per commit, the occluded passes, and what the frame callbacks do for hidden windows.

## Measured (QEMU KVM, 400x300 window, `tools/wayland/zerocopy.sh`, per commit)

Counters: `/proc/frames` `frames.blit.*` (copy in `WM_BLIT`) and `frames.comp.*` (compositor), see `kernel/fs/procfs/pfblit.fi`.

| | before | after |
|---|---|---|
| full damage: pixels copied pool -> window | 120000 | 120000 |
| small damage 32x32: pixels copied | 1024 | 1024 |
| 3 corner rectangles 16x16: pixels copied (incl. one self-healing full commit per 240) | 120000 (bounding box) | 1960 (768 without the heal commit) |
| 3 corner rectangles: copy us / compose us per commit | 737 / 981 | 21 / 48 |
| composes per commit with 3 rectangles | 1 (one rectangle) | 1 (3 deferred blits + 1 closing) |
| small damage: compose us per commit | 38 | 25 (desktop fill and lower windows skipped) |
| frame callbacks, client waits for each one | 45-49 per second, driven by the poll timeout | 52 per second, capped at 60 |
| frame callbacks while the window is minimized | 1 per commit | 0 |

Absolute microseconds are QEMU numbers; the ratios and counts are what matters. Real device numbers (Firefox scrolling, Teams call) are
still to be measured: the Surface was offline on 18.12.2026 (needs entry in project_needs).

## What changed

- **(a) Damage regions** (`kernel/user/wl_damage.fi`): up to 4 rectangles per surface, touching ones merge, a full list folds the new
  rectangle into the partner that grows least. `take_rects` clips them to the xdg geometry; `paint_surface` copies each one. A commit
  without damage, a geometry/scale change and every 240th commit still copy everything (self-healing for clients that forget damage).
- **One compose per commit** (`WM_BLIT` bit 32 = deferred, `wl_blit.blit_deferred` / `wl_blit.compose`): rectangles and the bands around an
  opaque child subsurface only copy and damage, the closing zero-size blit composes once. Before, every band composed.
- **(c) Occlusion culling** (`kernel/ui/wm/wmcull.fi`, hook in `wmcompose.compose_rect`): when an opaque plain window (no blur, glass,
  animation, drag, rounded corner margin) covers the damaged rectangle, the desktop fill and every window below it are skipped, so a
  maximized client is copied to the frame buffer once. Word `nocull` is the fallback/counter-proof; `ax.mag` and the pixelguard reference
  render never cull, so gate `pixelguard` compares a culled frame against an unculled render.
- **(d) Frame callbacks** (`wl_frame.fi`, `wd_surface.hold_hidden_callbacks`): at most every 16 ms (60 Hz) and `wayd` shortens its poll to
  the time left (`wl_frame.wait_ms`); a callback of a hidden (minimized/peeked) window is held and answered when the window shows again.
  Not done: occlusion by other windows (a fully covered window still gets callbacks), and a real vblank clock (wayd has no vblank event;
  the window server presents at its own pace).

## Subsurfaces: row blocks instead of pixel fills (29.12.)

A child surface (Firefox draws its whole content in one) with an ARGB buffer was painted pixel by pixel as soon as the
damage touched a transparent pixel, one `WM_FILL` call per colour run, followed by a whole-window `WM_FLUSH`. Now
`wd_paint.blit_sub` sends opaque rows as blocks and shades only the remaining rows into a scratch row; `WM_BLIT` is the
only write path, so damage is exact. `ZC_LARGE=1` (1824x1000 window on 1920x1080, QEMU KVM, loaded server):

| ARGB layer with 12 px rounded corners, per commit | before | after |
|---|---|---|
| full damage, commit to reply | 594 ms | 16 ms |
| 32x32 damage, commit to reply | 17 ms | 0.23 ms |

## Not done: (b) shm buffer as compositor source without the first copy

The window server already has shared window buffers (`WM_SETBUF`/`WM_DAMAGE`, `docs/COMPOSITOR.md` S3) that native apps use with no copy.
For `wl_shm` the pieces that are missing:
1. the pool fd comes from the client's `memfd_create` without `MFD_FRAMES`; `WM_SETBUF` only accepts frame-run memfds. Firefox uses one pool
   per buffer (offset 0, stride = width*4), so it would fit, other clients use one pool with several buffers (offsets).
2. the compositor reads windows with the row length of the window width; a pool buffer has its own stride and offset.
3. XRGB buffers need the alpha byte cleared; the copy does it now (`blit_clear_alpha`), a foreign buffer must not be written by the server.
4. `wl_buffer.release` must wait until the next commit replaced the window's buffer, and a client crash must leave the frames alive until then.
Estimated gain: copy 1 of 3 (the earlier S3 measurement, `docs/COMPOSITOR.md` "next bottleneck", says the copy alone did not move the frame
time, so measure on the device first: Firefox scroll with `frames.blit.copy_us` against `frames.comp.us`).

## Prepared only

`linux-dmabuf` (`wd_dmabuf.fi`, already negotiated) and overlay planes stay with the GPU worker (Mesa route). The scan-out of a culled
maximized window is the natural place for a plane flip: `wmcull.cover_z` already tells which window covers the whole rectangle.
