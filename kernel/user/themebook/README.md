# themebook

The desktop's side of themes. Theme files are read, checked and written only by Firn's
`fui.themeio` (format: its `FORMAT.md`); this folder decides where they live and what they do to
the running system.

- `shelf`: the list (own, account, shipped). `actions`: apply, revert, save, export, import,
  remove. `account`: copies next to the account's files.
- `look`: the desktop look of a parsed theme. `state`: writes `/etc/theme.conf` and
  `/etc/taskbar.conf`. `themeconf` (kernel profile): single keys of `theme.conf`.
- `stylesheet`: `<id>.fss` beside a theme becomes `/etc/style.fss` (checked by `fuiscene/lookfile` when read). It travels
  with the theme: import, export, "save as", account copy and removal take it along. `theme.conf`
  records its stamp so running programs notice.
- `legacy`: presets saved before the shared format (files without a suffix in
  `/etc/themes.local/` and the account folder) become user themes; the old files stay.

Callers: `kernel/user/theme.fi` (the `theme` command), the Settings theme page,
`colorscheme.fi` (`themeconf` only).

The collected heap needs `/proc` (boot words `osum vfs`); without it the list is empty. Own themes
are stored under `$HOME/.config/fui`, so a session without `HOME` cannot save or import.

Gates: `tools/themereader/run.sh` (one reader, host), `tools/themestore/run.sh` (QEMU).
