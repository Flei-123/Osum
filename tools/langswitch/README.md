# langswitch

Gate: the per-user language (`/users/<name>/config/locale`) wins over `/etc/locale.conf` in a real sign-in.

- Run: `bash tools/langswitch/run.sh <ODB=1 image build dir> [<older image dir>]`
- Pushes the dev permissions so `jarvisd -i login` is allowed, signs in as tester, shoots the desktop and four apps, OCRs them (`tools/i18naudit/check.py ocr`).
- Counter-proofs: user locale `de` must show German words; an optional older image too.
- D live: user locale=de, taskmgr / settings opened one at a time, locale changed to en while open, window must lose German words (before: German).
