# kernel/ui/wm

Kernel window manager submodules (layout, event ring, input routing, compositing, tiling, chrome, trust dialogs).

- `wmlayout.fi` shared window/state offsets and WM event constants (`E_WHEEL=9`, `E_HWHEEL=10`, `E_SCROLL_Y=11`, `E_SCROLL_X=12`, `E_SCROLL_END=13`).
- `wmevent.fi` per-window event ring with move and same-axis sub-pixel scroll coalescing (never coalesces across `E_SCROLL_END`).
- `wminput.fi` pointer/wheel/touchpad-scroll dispatch (`wheel_out`, `hwheel_out`, `scroll_out`) with scroll-window tracking for `E_SCROLL_END`.
- `wmzoom.fi` Ctrl+wheel as the zoom key sequence (`ESC [ 45|46 ; 5 ~`) per notch, same bytes as Ctrl+Plus/Minus from `drv/hid/kbd.fi`.
- `wmcursor.fi` / `wmcurimg.fi` hardware cursor dispatch (virtio-gpu, vmsvga, Intel Gen9/Gen12 64x64 ARGB32) with software-cursor fallback.
- `wmgrab.fi` starts the server's move / edge-resize drag; callers: pointer press (`wminput.fi`) and the client request `WM_STATE WS_GRAB` (wayd, xdg_toplevel.move/resize). `WS_GRIPS` gives frameless client-decorated windows the resize edges.
- `wmtitledemo.fi` test bed (word `hwheeltest`): synthetic title-bar presses for gate `titledbl`; the double-click maximise fires on the second release only without a drag (`title_double`/`title_release` in `wminput.fi`, slot `S_STRIPDBL`).
- Entry point: `kernel/ui/wm.fi`.
- Gates: `tools/hidwheel`, `tools/wm`, `tools/wmheads`, `tools/cursor`, `tools/desktop`, `tools/titledbl`.
