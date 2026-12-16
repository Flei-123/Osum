# assets/src -- sources the shipped assets are cut from

| file | licence | what it feeds |
|---|---|---|
| `OsumSans-Regular.ttf`  | SIL Open Font License 1.1 (`../LICENSE-OFL-osum-sans.txt`) | `../osum-sans.ttf` (copy, octet for octet) and Linux apps (`tools/linuxapps/fxfonts`) |
| `OsumSans-Semibold.ttf` | SIL Open Font License 1.1 | `../osum-sans-bold.ttf` (copy) and Linux apps |
| `Inter-Regular.ttf`, `Inter-SemiBold.ttf` | SIL Open Font License 1.1 (`../LICENSE-OFL-inter.txt`) | only `tools/mockup/build.py` (HTML mockups); no longer the system font |

Osum Sans comes from the firnfont project (`fonts/osum-sans/`), a modified Selawik. Line metrics hhea/typo 1984/-494
(1.210 em), the usWin values enclose the glyph bounding box, so no text is clipped. It covers the 339 characters
of the old cut plus three dashes/quotes (342 mapped). `tools/i18n/run.sh` checks the character set.
Update: copy both files from firnfont, `cp` them to `../osum-sans.ttf` / `../osum-sans-bold.ttf`, run `tools/wm/run.sh`.

## Fallback fonts (G-009 / r1084)

| file | licence | what is cut from it |
|---|---|---|
| `DejaVuSans.ttf` (fonts-dejavu-core 2.37) | Bitstream Vera licence, DejaVu changes public domain (`../LICENSE-dejavu.txt`) | `../osum-symbols.ttf` by `tools/design/mkfallback.py` |
| `NotoEmoji-Variable.ttf` (Noto Emoji, monochrome, variable) | SIL Open Font License 1.1 (`../LICENSE-OFL-noto-emoji.txt`) | `../osum-emoji.ttf` by `tools/design/mkfallback.py` (frozen at wght 400) |

`osum-sans.ttf` has no arrows, no Latin Extended-B and no Emoji. `fuiglyph` loads the two cuts
(`/lib/symbols.ttf`, `/lib/emoji.ttf`) on the first miss only and asks them in that order. The cuts carry only code points the
sans lacks. The name table is dropped (the Vera licence forbids modified copies named "Vera"/"Bitstream").
`python3 tools/design/mkfallback.py assets/src/DejaVuSans.ttf assets/src/NotoEmoji-Variable.ttf assets/osum-sans.ttf
assets/osum-symbols.ttf assets/osum-emoji.ttf` reproduces both.
