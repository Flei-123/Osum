# fxfonts -- Osum Sans for Linux apps

Puts Osum Sans into a Linux app root (`/usr/share/fonts/osum-sans`, `/etc/fonts/local.conf`) so fontconfig clients such as
Firefox use it for `sans-serif` / `system-ui`. DejaVu stays installed as the fallback for glyphs Osum Sans lacks;
`font-droid-nonlatin` (Apache-2.0) covers Chinese, Japanese and Korean.

- `install.sh <root>` -- copies the fonts and `local.conf`; called by `../prep-firefox.sh`.
- `local.conf` -- fontconfig preference list.
- `check.sh <fx-root>` -- gate: fc-match answers Osum Sans after install, DejaVu without it, and a font
  holds CJK characters (counter-proof without the Droid fonts).
