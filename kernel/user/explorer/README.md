# kernel/user/explorer — file manager modules

Purpose: the file manager program (`kernel/user/explorer.fi`), split by responsibility.
Shared state lives in `expbase`; the model (`kernel/user/expmodell.fi`) and the places pane
(`kernel/user/exporte.fi`) sit next to the program file. The window asks for frosted glass
(`fuiscene.set_glass`); everything is drawn by fUi.

- `expnav` — command bar, address bar, search field, pane clicks, opening files; `enter_folder` is the one way into a folder (it also leaves the start page)
- `expwork` — list/tree tables, tabs (each remembers its location; the start page is the empty one)
- `expstart` (layout and painting) / `expstartdata` (item counts, recent files, drive figures) — the start page
- `expdetails` — the detail pane (picture or file icon, facts, "Open")
- `expnames` — the only place that turns a path into the name shown (drive, translated home folders)
- `exprecent` — navigated folders (taskbar jump list) and opened files (start page)
- `expmenu` — menus and key dispatch, item context menu rows (registry context CTX_EXPLORER_ITEM)
- `exptransfer` (window lifecycle, job start, per-frame tick) / `exptransferscene` (fUi scene: cards, window height) / `exptransferdraw` (canvas painters, widget keys) / `exptransferfmt` (texts) — non-blocking file transfer progress dialog (speed area graph, pause/resume/cancel, collapsible details, multi-job stacking)
- `expsym` — line symbols as fuiscene icon words (`kernel/user/dsword.fi`), used where
  `kernel/user/expicons.fi` ships no themed picture. Which picture a file gets is decided in
  `expmodell.file_art` only.

Start (vmodus 4) is the default view of a plain launch; folder paths come from `kernel/user/knownfolders.fi`.

Gates: `tools/knownfolders/run.sh`, `tools/explorer2/run.sh`, `tools/explorer3/run.sh`, `tools/explorer4/run.sh`,
`tools/explorericons/run.sh`, `tools/midline/run.sh`, `tools/exptransfer/run.sh`.
