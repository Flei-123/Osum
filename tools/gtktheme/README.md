# tools/gtktheme

Generates the GTK3 themes `Osum-dark` / `Osum-light` (`assets/gtktheme/`) and the Firefox profile stylesheet
`assets/xfx/userChrome.css` from the fUi palette sources (`assets/palette/dark.tsv`, `assets/schemes/day.scheme`)
through `gtk3.css.in` / `firefox-chrome.css.in`; no colour lives in the templates.

Native frame parity: `nativetokens.py` reads caption button width (`CAP_W0`, `wmlayout.fi`), title bar height
(`TITLE_H0`, `wmgeom.fi`, GTK header bars), window radius and body font (`lib/fui/tokens.fi`); templates only carry
placeholders. The Firefox tab strip is the exception: it holds tabs, so it keeps Firefox's own height (as high as the
address bar row) and the sheet must not size it (`tabstrip_check.py`).

Square caption buttons (native width, full strip height, 10 px line glyphs, red close hover `#c42b1c`) come from `userChrome.css`:
Firefox 151 paints its round grey buttons on `.titlebar-button > .toolbarbutton-icon`, so that element (not the button)
is restyled; the glyphs are inline SVG data URIs, independent of the guest icon theme. One file serves both modes
(light roles plain, dark roles in `@media (prefers-color-scheme: dark)`).

Delivery on the device: `tools/ota/overlay-assets.txt` ships it as `/usr/share/xfx/userChrome.css`;
`kernel/user/xfxrun.fi` copies it to `~/.xfx/profile/chrome/userChrome.css` before every Firefox start (built-in
fallback = hide the sandbox notice only). `assets/xfx/user.js` enables `toolkit.legacyUserProfileCustomizations.stylesheets`.

- `python3 tools/gtktheme/gen.py write|check` — regenerate / verify.
- `run.sh` — gate `gtktheme` (host: outputs match the sources, sheet fits the launcher buffer). `GTKTHEME_QEMU=1
  GTKTHEME_WD=<prep-firefox wd>` also boots Firefox (`tools/linuxapps/csdbar.sh`) and checks the title bar tone and
  the caption buttons (`captionbuttons_check.py`: square flat buttons, no grey circle; `tabstrip_check.py`), dark and light, plus counter-probes;
  `GTKTHEME_SCALES` (default `150 200`) adds idle shots at those scales for the height check (set empty to skip).
- Install in the guest test: `csdbar.sh` copies the CSS to `/usr/share/themes/<name>/gtk-3.0/` (`GTK_THEME`) and the
  sheet to `/usr/share/xfx/`.
