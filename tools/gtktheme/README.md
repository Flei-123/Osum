# tools/gtktheme

Generates the GTK3 themes `Osum-dark` / `Osum-light` (`assets/gtktheme/`) from the fUi palette sources
(`assets/palette/dark.tsv`, `assets/schemes/day.scheme`) through `gtk3.css.in`; no colour lives in the template.
Win11 caption buttons (46 px square, red close on hover) are part of the template.

- `python3 tools/gtktheme/gen.py write|check` — regenerate / verify.
- `run.sh` — gate `gtktheme`; `GTKTHEME_QEMU=1 GTKTHEME_WD=<prep-firefox wd>` also boots Firefox with
  `CSD_THEME=Osum-dark` (`tools/linuxapps/csdbar.sh`) and checks the title bar tone and flat caption buttons (`titlebar_check.py`).
- Install: `csdbar.sh` copies the CSS to `/usr/share/themes/<name>/gtk-3.0/` and exports `GTK_THEME`.
