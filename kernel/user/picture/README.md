# picture/

The one loader from picture files (PNG, BMP, JPEG, GIF) to screen pixels. Header first, then decode at the
size the caller asks for, upright (EXIF), with memory bounded by that size for baseline JPEG.

| Module | Job |
|---|---|
| `picload.fi` | open, limits (file size, pixel count), status codes, decode |
| `pichead.fi` | kind, size and orientation from the headers |
| `picshrink.fi` | row-wise area shrink and EXIF turn |
| `picfit.fi` | target sizes and thumbnails |

Callers: `viewer/image/`, `explorer/exppreview.fi`, `expdlg.fi`, `uikit/wpimage.fi`, `cliphist/clipthumb.fi`.
Gate: `tools/picload/run.sh`.
