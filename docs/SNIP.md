# Snipping tool (L-008 / r762, unified in r2032)

One program, `/bin/snip` (sources: `kernel/user/snip/`, see its README). Gate: `tools/snip/run.sh`.

| Want | How |
|---|---|
| Region, window or full screen | `Win+Shift+S` or the app: frozen dimmed picture, drag / click a window / "Full screen"; `Esc` cancels |
| Whole screen at once | `Print` key |
| Without any window | `snip -q`, `snip -a window`, `snip -g x y w h`; `-o file.png`; `-v seconds` delay |
| Editor | `snip -e`: capture again, crop, rectangle, arrow, pen, marker, pixelate, save |

Every capture ends the same way: PNG in `~/Pictures/Screenshots/Screenshot-N.png` (or `-o`), clipboard
entry (picture file, or `bild:<path>` when the bus cannot take it) and a notification.

Launching: the taskbar and jarvismini start `/apps/snip.osp/start`, the file the Store replaces on updates.

## Updating devices that still have `/bin/snipt`

`snip` is a Store app, so a system update never writes `/bin/snip` while `/apps/snip.osp` exists. That is
harmless here: old image bundles keep pointing at `/bin/snipt` until the Store package arrives, the old
program accepts `-q`, and the new one accepts `-r`, so both orders (system first, Store first) work.
`/bin/snip` on such a device stays at its old version until a reinstall.

## Permissions

The only capture is reading `/dev/fb` (`snipcap.fi`); the kernel decides who may open it.
