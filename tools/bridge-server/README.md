# Bridge server

`bridge_server.py` (+ `legacy.py`) is the service behind `store.fleitec.com/bridge/*` and the old `/bruecke/*` (systemd unit `bruecke`, installed in `/root/bruecke`, data `/srv/bruecke`). Names and dialects: `docs/BRIDGE.md` part II.

- `python3 tools/bridge-server/test_pairing.py` code pairing (pending, redeem, forget, TTL, cap, limiter)
- `python3 tools/bridge-server/test_enroll.py` enrollment tokens (`hello <pub> <token>` pairs a NEW key for the token owner; wrong/revoked/blocked fall back)
- The `info` wire line may carry `hw=<hex>`: a stable machine id (hash of the SMBIOS identity from `/proc/hwid`) the bridge keeps as `info.hw_id`; Jarvis uses it to recognise a live stick that comes back with a new key and MAC. `/bridge/forget` also clears the enrollment owner.
- `enroll.py create --uid <uid>` / `list` / `revoke <hash prefix>` manages `/srv/bruecke/enroll_tokens.json` (only SHA-256 stored; image builds take the token via `JARVIS_ENROLL_TOKEN=<file>`)
- `python3 tools/bridge-server/test_input_jobs.py [server.py]` input jobs: `type`/`login` go out as `input <word>` + text payload (`jobwire.py`); pass the old main `bridge_server.py` as counter-check (red)
- `python3 tools/bridge-server/test_why.py` current names, `test_legacy.py` old names (need `cryptography`, ports 18091/18092)
- `why.py [device]` prints why a device is offline
- `vmtest_stage1.py` / `vmtest_stage2.py` drive a VM against the live bridge
