# tools/searchbus

QEMU gate of the start menu bus search provider (`search=bus:<prefix>`, docs/SEARCH-PROVIDERS.md section 2).

- `run.sh`: boots two guests (provider declared / not declared) with the broker and the test provider
  `kernel/user/searchdemo.fi`; `script.txt` types `kiwi`, `ghost`, `boom`, `hang`, `slow`, `gone` and checks the serial log:
  start on demand, dropped unknown id, local failure, slow + hard stop, late rows appended, refused activate keeps the menu.
- `sdemo.actions`: the action manifest of the test provider (installed only into the test image).
- Host side of the same code: `bash tools/startsearch/run.sh` (state machine, `host_bus.fi`).
