# assets/brand

The product mark (the X). `mark.svg` is the only source; everything else is derived from it:

| derived file | used by | after a change |
|---|---|---|
| `signet-1024.png` | boot picture (`tools/bootloader/mklogo.py` -> `/osboot.logo`) | `rsvg-convert -w 1024 -h 1024 mark.svg -o signet-1024.png` |
| `mark_svg` in `kernel/user/taskbar/tbstartlogo.fi` | start button | copy the line, adjust both lengths |

Gate `startlogo` turns red when one of them differs from `mark.svg`.
