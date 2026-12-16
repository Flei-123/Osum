# tools/qsplate

Gate `qsplate`: the quick settings tiles keep their flat style (no plate behind the label) after the panel was rebuilt many
times (six theme switches, Esc, reopen) at 100 %, 150 % and 200 % UI scale. `check.py` reads the panel's own geometry report
(`qs: open|kachel|plate`) and probes the label band of every tile in each picture. Counter-proof in `run.sh`: a tree whose flat
tile rules are never added (the Surface symptom 12.12.2026) must turn the check red.

Related: `kernel/user/fuiscene/fsbase.fi` (`first_in_build`), `tools/qsfui` (look of the panel).
