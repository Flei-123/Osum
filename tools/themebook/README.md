# tools/themebook

Theme files for host scripts, read by the system's own reader (`fui.themeio`), never parsed by
hand.

- `themetool.fi`: `field`, `preset` (desktop look as `key=value`), `convert`, `check`.
- `themefield.sh`: builds and runs `themetool` for shell scripts.
- `themefile.py`: the same for Python scripts.

Callers: the image build scripts, `tools/brand/editionprofile.py`, `tools/themestore/`,
`tools/themereader/run.sh`.
