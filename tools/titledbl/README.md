# tools/titledbl

Gate `titledbl`: a double click on a window title bar maximises on the second button release, and only if the pointer was not dragged in between (Windows behaviour). That is what lets a touchpad tap-and-hold drag the window instead of maximising it.

- `run.sh` boots the kernel with word `hwheeltest`; `kernel/ui/wm/wmtitledemo.fi` feeds synthetic presses to `wminput.on_mouse_btn` and prints `td:` lines. The counter-proof builds a second kernel with the pre-fix `wminput.fi` (`OLD_BASE`).
- Code under test: `title_double` / `title_release` in `kernel/ui/wm/wminput.fi`, slot `S_STRIPDBL` in `wmlayout.fi`.
- Related: `tools/padtap` (touchpad contact sequences end to end), `tools/hidwheel` (same word).
