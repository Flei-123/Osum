# kernel/ui/wm

Kernel window manager submodules (layout, event ring, input routing, compositing, tiling, chrome, trust dialogs).

- `wmlayout.fi` shared window/state offsets and WM event constants (`E_WHEEL=9`, `E_HWHEEL=10`, `E_SCROLL_Y=11`, `E_SCROLL_X=12`, `E_SCROLL_END=13`, touch `E_TOUCH_DOWN=14`, `E_TOUCH_MOVE=15`, `E_TOUCH_UP=16`, `E_TOUCH_CANCEL=17`).
- `wmtouch.fi` real touch: a finger that lands on a window with `F_TOUCH` (client opt-in `WS_TOUCH`) becomes E_TOUCH_* (a, b = window x, y; c = finger slot), bound to that window until it lifts; other fingers stay mouse emulation (`hidin.touch_apply`). Gate `touchptr` (`tools/touch/run.sh`).
- `wmevent.fi` per-window event ring with move and same-axis sub-pixel scroll coalescing (never coalesces across `E_SCROLL_END`).
- `wminput.fi` pointer/wheel/touchpad-scroll dispatch (`wheel_out`, `hwheel_out`, `scroll_out`) with scroll-window tracking for `E_SCROLL_END`.
- `wmzoom.fi` Ctrl+wheel as the zoom key sequence (`ESC [ 45|46 ; 5 ~`) per notch, same bytes as Ctrl+Plus/Minus from `drv/hid/kbd.fi`.
- `wmcursor.fi` / `wmcurimg.fi` hardware cursor dispatch (virtio-gpu, vmsvga, Intel Gen9/Gen12 64x64 ARGB32) with software-cursor fallback.
- `wmptrsize.fi` pointer size setting (`pointer.size` 1..4): repaint/hardware-cursor hide on change, boot self-test lines (gate `tools/pointersize`, `tools/ptrcfg`).
- `wmghost.fi` drag ghost: translucent preview (page icon, first item name, count badge) at the pointer while a drag payload is on the bus and the left button is held; painted by `wmcompose.fi` under the cursor, synced from `wminput.fi` pointer events and Esc cancel in `wmkeys.fi`. Gate `ghost` (`tools/ghost/run.sh`).
- `wmgrab.fi` starts the server's move / edge-resize drag; callers: pointer press (`wminput.fi`) and the client request `WM_STATE WS_GRAB` (wayd, xdg_toplevel.move/resize). `WS_GRIPS` gives frameless client-decorated windows the resize edges.
- `wmresize.fi` edge-drag resize coalescing: `wminput.fi` only queues the newest target size; `wmcompose.compose_frame` applies it at most once per 16 ms under the compose lock, the button release applies the rest. Counters `req`/`app`/`unl` in the `wm: gezogen` serial line. Gate `resizeburst` (`tools/resizeburst/run.sh`).
- `wmtitledemo.fi` test bed (word `hwheeltest`): synthetic title-bar presses for gate `titledbl`; the double-click maximise fires on the second release only without a drag (`title_double`/`title_release` in `wminput.fi`, slot `S_STRIPDBL`).
- `wmsnapdemo.fi` test bed (word `hwheeltest`): drags a server-decorated and a frameless client-decorated (wayd/Firefox: `F_GRIPS` + `WS_GRAB`) window to every screen edge and back through `wminput.on_mouse_btn`, prints `sn:` rows for gate `snap`. Edge snap itself (`snap_ok`, `snap_zone`, `float_drop`, `float_unmax`) lives in `tiling.fi`; `user_window` decides which windows snap (server frame or `F_GRIPS`).
- Entry point: `kernel/ui/wm.fi`.
- Gates: `tools/hidwheel`, `tools/wm`, `tools/wmheads`, `tools/cursor`, `tools/desktop`, `tools/titledbl`, `tools/snap`, `tools/ghost`, `tools/resizeburst`.
