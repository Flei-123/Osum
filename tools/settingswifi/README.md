# tools/settingswifi

Gate `settingswifi` (QEMU): the Settings Wi-Fi page with and without a (fake, `iwlfhtest`) adapter, scale 1 and 2, adapter hotplug while the page is open.

- `run.sh [<outdir>]` — entry point (start through `/root/jarvis/bin/heavy`); builds mutant `settings.elf` copies as counter-probes.
- `check.py` — OCR judge for one screenshot (message / Refresh / Connect visible).
- `ids.py` — the page's binding ids/buffers must line up with the adapter tables.

Password field width: once the adapter appears on the open page (hotplug runs `hot1`/`hot2`) the field must fill its row (`settings: rect name=wpw ... w=` >= 200); the no-`fill_row` mutant (`mutwpw1`, also a hotplug run) must stay narrower.
