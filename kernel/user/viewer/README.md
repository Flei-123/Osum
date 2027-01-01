# Viewer (`/bin/viewer`)

One program for pictures, PDF files, video and music. Entry point `kernel/user/viewer.fi` (command line); callers:
the Explorer (`etc/handlers.conf`), the start menu (`assets/apps/viewer.osp`), the taskbar jump list.
The old names `pdfview` and `vplay` are second names of the program (`kernel/user/retired.fi`).

## Shell (this folder)

| Module | Job |
|---|---|
| `vwshell.fi` | window, opening a file, previous/next, drop, global keys (Ctrl+Left/Right, Ctrl+O) |
| `vwbar.fi` | header, the shared flat tool button, full screen for image and PDF |
| `vwhome.fi` | screen without a file: open button, errors, recently opened |
| `vwfolder.fi` | the showable files next to the open one |
| `vwkind.fi` | file type from the content, the name only as a fallback |
| `vwreg.fi` | registry: kind -> module |
| `vwapi.fi` | the module interface and the requests a module hands to the shell |
| `vwfile.fi`, `vwtext.fi` | file dialog, drop, recent list; line building |

## Modules

`image/` pictures (files are read through `../picture/`, limits there; the view keeps at most 16 MP), `pdf/` documents, `playback/` video and music (engine and player parts in `../vplay/`).

A new type: one line per format in `vwkind.fi`; a new kind gets a folder exporting `module() -> vwapi.Module`
and one line in `vwreg.fi`. Modules never import the shell.

Buffers, fonts and the media session are set up on the first file of their kind.

## Command line

`viewer [file]`, `viewer -i <file>` (decode report), `viewer -s <out> <in>` (convert to PNG/JPEG),
`viewer --info <pdf>`, `viewer --render <pdf> <page> <percent> [word]`, `viewer <pdf> --find <word>`,
player options `-t -n -p -q -g -w <ms>`.

## Gates

`tools/bild`, `tools/picload`, `tools/viewerkind`, `tools/pdf`, `tools/pdfbar`, `tools/vplay`, `tools/vplayui`, `tools/vplaysubs`.
