# tools/i18naudit

Host-only checks that UI text comes from the `locale/<lang>/messages` catalogs.

- `run.sh` — gate `i18naudit` (tools/qa/gates.tsv).
- `check.py` — German-literal scan of the converted sources (`files.txt`), key/parity checks, OCR helpers.
- `scan.py` — read-only count of hard-coded UI strings per UI program (german / english / missing catalog keys).
  `--ratchet` fails when a total rises above `baseline.json`; after cleaning up run `python3 -I tools/i18naudit/scan.py --update` and commit the baseline.

Language source: `kernel/user/msg.fi` reads `/users/<name>/config/locale` (settingsd key `locale.language`);
processes running as root (taskbar, desktop, task manager) use the signed-in session user.
