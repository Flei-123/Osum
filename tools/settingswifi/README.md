# tools/settingswifi

Gate `settingswifi` (QEMU): the Settings Wi-Fi page with and without a (fake, `iwlfhtest`) adapter, scale 1 and 2, adapter hotplug while the page is open.

- `run.sh [<outdir>]` — entry point (start through `/root/jarvis/bin/heavy`); builds mutant `settings.elf` copies as counter-probes.
- `check.py` — OCR judge for one screenshot (message / Refresh / Connect visible).
- `ids.py` — the page's binding ids/buffers must line up with the adapter tables.

The password field and Connect button live in the unfolded network tile now (gate `wifitile`), not on the page.

- `failtext.sh` -- host gate `settingswififail`: with `fake=wififail` (settings preview) the Wi-Fi page shows the reason text of `fail=<token>`; the tree before is red.
