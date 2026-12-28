# tools/qsnet

Gates for the Wi-Fi page of the quick settings (`kernel/user/qsnet*`, `kernel/user/qspanel/qpw*.fi`).

- `run.sh`: the network tile opens the page, the picture changes, Escape closes (`qsnet`).
- `wifi.sh`: password rules and failed links against the fake 8265 test bed (`qsnetwifi`).
- `list.sh [1|2|15]`: long list, scrolling, forms inside the list (`qsnetlist`); 15 = 150 percent via EDID.
- `check.py`: boxes of the trace and names read from a picture; `selftest` proves that it refuses broken input.
