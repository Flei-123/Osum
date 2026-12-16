# kernel/user/explorer — file manager modules

Purpose: the file manager program (`kernel/user/explorer.fi`), split by responsibility.
Shared state lives in `expbase`; the model (`kernel/user/expmodell.fi`) and the places pane
(`kernel/user/exporte.fi`) sit next to the program file.

- `expnav` — command bar, toolbar buttons, address bar, search field, pane clicks
- `expwork` — list/tree tables, tabs, the symbol of each entry
- `expmenu` — item context menu rows (registry context CTX_EXPLORER_ITEM)
- `exptransfer` (window lifecycle, job start, per-frame tick) / `exptransferscene` (fUi scene: cards, window height) / `exptransferdraw` (canvas painters, widget keys) / `exptransferfmt` (texts) — non-blocking file transfer progress dialog (speed area graph, pause/resume/cancel, collapsible details, multi-job stacking)
- `expsym` — the file manager's fUi symbols (file types, drive, up) as fuiscene icon words
  (`kernel/user/dsword.fi`); themed pictures from `kernel/user/expicons.fi` still win

Start (vmodus 4) is the default view of a plain launch; folder paths come from `kernel/user/knownfolders.fi`.

Gates: `tools/knownfolders/run.sh`, `tools/explorer2/run.sh`, `tools/explorer4/run.sh`, `tools/midline/run.sh`, `tools/exptransfer/run.sh`.
