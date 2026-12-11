# wayd modules

Wayland server (ring 3), split by protocol area. Entry point: `kernel/user/wayd.fi` (event loop, `wd_dispatch`).

- `wd_dispatch` – routes a request to the handler of its interface.
- `wd_surface`, `wd_xdgnav`, `wd_popup`, `wd_subtree` – surfaces, xdg_surface/toplevel/popup, window creation in the wm.
- `wd_csd` – decoration policy: which `app_id`s draw their own title strip (client side) – everything else gets our
  server title bar. Also feeds `zxdg_toplevel_decoration_v1` and `org_kde_kwin_server_decoration`.
- `wd_toplevel` – xdg_toplevel requests on the window: move, resize, maximize, minimize (WM_STATE `WS_GRAB`, ...).
- `wd_ext` – viewporter, decoration objects, text input, cursor shape.
- `wd_wmcall` – window-server call numbers wayd uses.

Tests/gates: `tools/linuxapps/gate.sh` stage F9 (`csdbar.sh`, Firefox with one bar), `tools/wayland/*.sh`, `tools/foot/*`.
