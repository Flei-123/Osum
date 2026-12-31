# glasslevel

Gate for the one glass setting (Settings > Personalisation > Glass effect: off, subtle, strong) and the "clear" task bar.
One boot of the desktop; every step is clicked in Settings, so the whole way is covered: row, theme engine, window server,
page sheet, task bar.

- `run.sh` - entry point (start it through `heavy`): retired settings, the judge's own counter-proof, the boot, the pictures.
- `script.txt` - guest steps. `wallpaper.py` - bright and dark stripes, so that glass and an opaque surface differ.
- `judge.py` - compares the pictures. A step that changes nothing is red; off must be opaque; strong must show more of the backdrop than subtle.
  `run.sh` also wants the caption buttons of a glass window flush with its edge.

Code under test: `kernel/user/uitheme/thglass.fi` (what a level means), `fuiscene/page/pagesheet.fi` (`dark-strong.fss`,
`light-strong.fss`), `taskbar/tblook.fi`, `kernel/ui/wm/wmfrost.fi`.
Before 28.12.2026 five more settings (blur, tint, grain, task bar and window opacity) existed that a fixed value overrode.
