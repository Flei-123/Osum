# accentsync

Gate: Settings > Personalization accent swatches write `accent=` in /etc/theme.conf without the scheme list page, and the Quick Settings tiles show no stray label text.

- Run: `/root/jarvis/bin/heavy bash tools/accentsync/run.sh [<outdir>]`
- Judge: `check.py` (log `settings: accent hex= rc= own=`, tile band pixels, 4 counter-proofs).
