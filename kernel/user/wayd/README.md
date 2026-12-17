# wayd modules

Wayland server (ring 3), split by protocol area. Entry point: `kernel/user/wayd.fi` (event loop, `wd_dispatch`).

- `wd_dispatch` – routes a request to the handler of its interface.
- `wd_surface`, `wd_xdgnav`, `wd_popup`, `wd_subtree` – surfaces, xdg_surface/toplevel/popup, window creation in the wm.
- `wd_csd` – decoration policy: which `app_id`s draw their own title strip (client side) – everything else gets our
  server title bar. Also feeds `zxdg_toplevel_decoration_v1` and `org_kde_kwin_server_decoration`.
- `wd_toplevel` – xdg_toplevel requests on the window: move, resize, maximize, minimize (WM_STATE `WS_GRAB`, ...).
- `wd_ext` – viewporter, decoration objects, text input, cursor shape.
- `wd_wmcall` – window-server call numbers wayd uses (incl. `WS_FKEYS`: F12 / Ctrl+Shift letters go to Linux clients).
- `wd_seat` – pointer/key events -> wl_input / `wl_dnd` (drag and drop between windows); poll timeout is 2 ms for 300 ms after an input event.

Tests/gates: `tools/linuxapps/gate.sh` stage F9 (`csdbar.sh`, Firefox with one bar), `tools/wayland/*.sh`, `tools/foot/*`.
- `wd_touchwin.fi` / `wl_touch.fi`: wl_seat touch capability, `get_touch`, wl_touch down/motion/up/frame/cancel from E_TOUCH_*; a window gets `WS_TOUCH` only while its client holds a wl_touch (else the window server keeps emulating the mouse). Ungated at the wire level (compiles; synthetic kernel events in `tools/touch/run.sh`).
