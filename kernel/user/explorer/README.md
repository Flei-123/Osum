# kernel/user/explorer — file manager modules

Purpose: the file manager program (`kernel/user/explorer.fi`), split by responsibility.
Shared state lives in `expbase`; the model (`kernel/user/expmodell.fi`) and the places pane
(`kernel/user/exporte.fi`) sit next to the program file. What the window shows is in `page/`.

- `expnav` — navigation, pane clicks, search, views, opening files; `enter_folder` is the one way into a folder (it also leaves the start page)
- `expwork` — list/tree tables, tabs (each remembers its location; the start page is the empty one)
- `expstartdata` — item counts, recent files, drive figures of the start page
- `exppreview` / `exppdf` — what a file looks like inside (picture, first page of a PDF, first words)
- `expdate` / `expnumber` — "Today, 18:12", "1,204", "8.1 MB" in the language of the user
- `expstatus` — the words of the status line; `expwindow` — where the window opens
- `expreport` — rectangles on the serial line for the gates
- `expnames` — the only place that turns a path into the name shown (drive, translated home folders)
- `expdrive` — the mounted drives: path, size and used room of each (statfs)
- `exprecent` — navigated folders (taskbar jump list) and opened files (start page)
- `expmenu` — menus and key dispatch, item context menu rows (registry context CTX_EXPLORER_ITEM)
- `exptransfer` (window lifecycle, job start, per-frame tick) / `exptransferscene` (fUi scene: cards, window height) / `exptransferdraw` (canvas painters, widget keys) / `exptransferfmt` (texts) — non-blocking file transfer progress dialog (speed area graph, pause/resume/cancel, collapsible details, multi-job stacking)
- `expsym` — line symbols as fuiscene icon words (`kernel/user/dsword.fi`), used where
  `kernel/user/expicons.fi` ships no themed picture. Which picture a file gets is decided in
  `expmodell.file_art` only.

Start (vmodus 4) is the default view of a plain launch; folder paths come from `kernel/user/knownfolders.fi`.

Gates: `tools/knownfolders/run.sh`, `tools/explorer2/run.sh`, `tools/explorer3/run.sh`, `tools/explorer4/run.sh`,
`tools/explorericons/run.sh`, `tools/midline/run.sh`, `tools/exptransfer/run.sh`, `tools/explorerglass/run.sh` (the look).
