# wayd modules

Wayland server (ring 3), split by protocol area. Entry point: `kernel/user/wayd.fi` (event loop, `wd_dispatch`).

- `wd_dispatch` – routes a request to the handler of its interface.
- `wd_region`, `wd_hit` – `wl_region`, input regions, and which (sub-)surface a pointer event belongs to.
- `wd_testctl` – window placement for the conformance suite (`tools/wlcs`), off on a normal system.
- `wd_surface`, `wd_xdgnav`, `wd_popup`, `wd_subtree` – surfaces, xdg_surface/toplevel/popup, window creation in the wm.
  A popup rises through `WS_TRANSIENT` (`wd_popup.raise_window`); keys it borrows go to the toplevel surface.
- `wd_paint`, `wd_subpaint` – client pixels into windows. An ARGB popup or drag icon is a per-pixel-alpha window (the
  window server blends it with whatever is behind); only surfaces of one tree are composed here. Gate: `waylandpopup`.
- `wd_alphablit` – a child surface into its window: opaque pixels as rectangles, only pixels with alpha one by one (Firefox:
  the rounded corners). Gate: `wayzerocopy`, phase `rounded`.
- `wd_compose` – the one compose per round of the event loop, after the clients got their answers. Nothing else in wayd
  composes or damages a whole window.
- `wd_deco` – who draws the title bar, from the protocol only (no app list): `zxdg_toplevel_decoration_v1.set_mode`,
  `org_kde_kwin_server_decoration.request_mode`, and client side when a window negotiates neither. Applied at commit.
- `wd_toplevel` – xdg_toplevel requests on the window: move, resize, maximize, minimize (WM_STATE `WS_GRAB`, ...).
- `wd_ext` – viewporter (creating a viewport), text input, cursor shape.
- `wd_view` – what a surface shows in window pixels: buffer, `wp_viewport` source/destination and client scale. Every
  reader of surface pixels goes through `load()`; a buffer of another size is resampled once per commit
  (`kernel/user/wl_scaled.fi`). Also turns both kinds of damage into window pixels.
- `wd_listen` – the listening unix socket (Wayland socket and X11 socket).
- `wd_x11` – X11 apps on demand: holds the socket of display `:0` and starts `xwayland-satellite` (Xwayland's window
  manager, an ordinary client of ours) at the first X connection; off when `runtime-x11` is not installed. The launchers
  announce the display through `kernel/user/x11env.fi`. Gate: `tools/x11/`.
- `wd_present` – when a frame reached the screen: releases `wl_surface.frame` callbacks and answers
  `wp_presentation` (clock = monotonic); both are held while the window is hidden.
- `wd_output` – the one output: `wl_output` (with its name from version 4 on) and `zxdg_output_manager_v1` (logical
  position and size).
- `wd_fracscale` – `wp_fractional_scale_v1`: the system percent in 120ths; `wd_scale` converts.
- `wd_rescale` – the system scale changed while clients run: new output scale, fraction and configure for all of them.
- `wd_activation` – `xdg_activation_v1`: a token carrying a genuine input serial restores a minimised window. It
  cannot raise or focus (the window server gives that to the taskbar only).
- `wd_primary` – `zwp_primary_selection`: middle-button paste between Wayland/X11 clients; no bridge to native programs.
- `wd_textinput` – `zwp_text_input_v3`: enter/leave with the keyboard focus; there is no input method, so nothing is composed.
- `wd_idleinhibit` – `zwp_idle_inhibit_v1`: keeps the kernel's idle clock fresh (`SYS_LOCK` op 14) while an inhibiting surface is on screen.
- `wd_gem` – client dma-bufs as handles on the render node; only virtio-gpu needs a host-to-guest copy (`../drmnode.fi` names the driver).
- `wd_fence` – a commit whose GPU rendering is not done: that client is held at the request (at most 100 ms), nobody else waits; gate `wayfence`.
- `wd_wmcall` – window-server call numbers wayd uses (incl. `WS_FKEYS`: F12 / Ctrl+Shift letters go to Linux clients).
- `wd_dragicon` – the icon surface of `wl_data_device.start_drag`: a frameless click-through window (tooltip layer) that follows the pointer while the drag runs; gate: section 7d of `tools/wayland/input.sh`.
- `wd_scale` – the one place for the system UI scale: `wl_output.scale` (ceil of `uikit/uiscale.fi` percent), `wl_surface.enter`, per-client window scale, per-surface buffer scale and the logical <-> pixel conversion. Inside wayd everything is in pixels; requests with sizes/positions (damage, window geometry, positioner, subsurface offset, drag icon offset) and events (configure, popup configure, pointer/touch coordinates) convert at the wire. Gate: `tools/wayland/scale.sh` (`wayscale`). Fractional scales (150 %, 175 %) are rounded up in `wl_output.scale`; for a client that binds `wp_fractional_scale_v1` the exact percent counts for all its surfaces (Firefox mixes both scales in one window), gate `tools/wayland/mixed.sh` (`waymixed`).
- `wd_wake` – the `WM_EVENTFD` descriptor in the poll set. Gate: `tools/wayland/input.sh` section 10.
- `wd_seat` – pointer/key events -> wl_input / `wl_dnd` (drag and drop between windows); input wakes `poll()` through `wd_wake`, the timeouts only pace what has no descriptor. The window server lets the pressed window keep the pointer; `free_pointer` gives it back when a drag and drop starts or a popup grabs on the press.

Tests/gates: `tools/winframe/run.sh` (one title bar per window), `tools/linuxapps/gate.sh` stage F9 (`csdbar.sh`, Firefox), `tools/wayland/*.sh`, `tools/foot/*`.
- `wd_touchwin.fi` / `wl_touch.fi`: wl_seat touch capability, `get_touch`, wl_touch down/motion/up/frame/cancel from E_TOUCH_*; a window gets `WS_TOUCH` only while its client holds a wl_touch (else the window server keeps emulating the mouse). Ungated at the wire level (compiles; synthetic kernel events in `tools/touch/run.sh`).
- Display path of one commit (`wd_surface.surface_commit` -> `paint_surface`): damage rectangles (`wl_damage`, up to 4 per surface, merged when they touch)
  -> one deferred `WM_BLIT` per rectangle/band (`wl_blit.blit_deferred`) -> one compose (`wd_paint.blit_done`). Frame callbacks (`wl_frame`, `wd_present`) are released at
  most every 16 ms and held while the surface's window is hidden (`wd_present.hold_hidden`). Child surfaces (`wd_alphablit.paint`) leave as opaque rectangles plus blended rows, through the same
  `WM_BLIT`. Costs per commit: `docs/DISPLAY-PATH.md`, gate `tools/wayland/zerocopy.sh`.
