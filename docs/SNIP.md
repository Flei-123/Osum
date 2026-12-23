# Snipping tool (L-008 / r762, unified in r2032)

One program, `/bin/snip` (sources: `kernel/user/snip/`, see its README). Gate: `tools/snip/run.sh`.

| Want | How |
|---|---|
| Region, window or full screen | `Win+Shift+S` or the app: frozen dimmed picture, drag / click a window / "Full screen"; `Esc` cancels |
| Whole screen at once | `Print` key |
| Without any window | `snip -q`, `snip -a window`, `snip -g x y w h`; `-o file.png`; `-v seconds` delay |
| Editor | "Edit" in the preview, or `snip -e` |
| Colour value of a pixel | "Colour" in the overlay, or `snip -m color`: `#RRGGBB` goes to the clipboard |
| Keep a capture on screen | "Pin" in the preview or the editor, or `snip -t` |

Every capture ends the same way: PNG in `~/Pictures/Screenshots/Screenshot-N.png` (or `-o`), clipboard
entry (picture file, or `bild:<path>` when the bus cannot take it) and a notification.

## Preview and editor

After `Win+Shift+S`, the app or `Print` a small preview appears above the taskbar: **Edit**, **Copy**,
**Pin**, **Save as**. It goes away after 8 s without input; the file and the clipboard entry already exist.

Editor tools: freehand pen (pen pressure from `/proc/touchev` changes the width), marker, arrow, rectangle,
text, numbered steps, pixelate, crop; six inks, three widths, undo/redo (`Ctrl+Z` / `Ctrl+Y`), capture again,
copy (`Ctrl+C`), save (`Ctrl+S`, overwrites the file it was opened from), save as. Mouse, touch and pen use the
same pointer path.

A pinned picture is an ordinary window on the floating layer (`window.float`); `Esc` or the title bar closes it.
If the right is missing the window stays in the normal layer and a notification says so. The pipette shows the
frozen screen undimmed and picks on release, so a finger can slide to the exact pixel.

Launching: the taskbar and jarvismini start `/apps/snip.osp/start`, the file the Store replaces on updates.

## Updating devices that still have `/bin/snipt`

`snip` is a Store app, so a system update never writes `/bin/snip` while `/apps/snip.osp` exists. That is
harmless here: old image bundles keep pointing at `/bin/snipt` until the Store package arrives, the old
program accepts `-q` (and ignores `-p`), and the new one accepts `-r`, so both orders (system first, Store first) work.
`/bin/snip` on such a device stays at its old version until a reinstall.

## Permissions

The only capture is reading `/dev/fb` (`snipcap.fi`); the kernel decides who may open it.
