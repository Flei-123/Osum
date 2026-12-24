# kernel/user/snip — the snipping tool (/bin/snip)

Entry: `kernel/user/snip.fi` -> `snipapp.run`. Callers: taskbar (Print, Win+Shift+S) and jarvismini,
both through `sniplaunch.fi`; the app bundle `assets/apps/snip.osp`; the shell. User doc: `docs/SNIP.md`.

| Module | Task |
|---|---|
| `snipapp` | command line -> capture -> save, or one of the windows |
| `snipargs` | the command line |
| `snipcap` | the only capture: `/dev/fb` into an XRGB picture, crop |
| `snipwins` | window rectangles from the window server |
| `snipfile` | the only way out: PNG, clipboard, notification |
| `snippath` | screenshot file names (also used by jarvismini) |
| `sniplaunch` | how other programs start the tool |
| `snipover` | full-screen picker (rectangle, window, full screen, pipette) |
| `snipoverbar` | the picker's toolbar card |
| `snipcolor` | pipette: pixel of the frozen screen as `#RRGGBB` and the read-out at the pointer |
| `snippin` | a picture pinned on top (`fuiscene.set_float`) |
| `snippeek` | small preview after a capture: edit, copy, pin, save as |
| `snipedit`, `snipbar` | editor window, its controls and dialogs |
| `snipgesture`, `snipstyle` | pointer gestures -> operations; chosen tool, ink, width |
| `snipstatus` | the line above the editor's picture |
| `snipplace` | where the editor and the preview window go (logical units) |
| `snipdoc` | operation list with undo/redo |
| `snipink`, `snippix` | rendering with fUi's painter; pixelate and crop |
| `sniplog` | serial log lines the gate reads |

Rules: capture, save and launch each have exactly one place (`tools/snip/rules.sh` enforces it).
Pen pressure comes from `fuiapp.hostpen`, the colour swatches from `fuiscene.swatch`, the offscreen
drawing hands the canvas back with `fuiapp.canvas_rebind` (without it the window paints into the picture).

Surfaces where a finger draws or selects (picker, editor) call `fuiscene.set_finger_drag`; without it the
window server turns a one-finger drag into scrolling.

Gate: `tools/snip/run.sh` (sections `hidpi.sh`, `input.sh`, `color_pin.sh`).
