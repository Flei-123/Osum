# tools/crashsrv — crash report collector

- `crashsrv.py` — HTTP receiver, `POST …/crash` (body ≤ 64 KiB, must start with `osum-crash 1`).
  `python3 -I tools/crashsrv/crashsrv.py --bind 127.0.0.1 --port 8096 --root /root/jarvis/data/crashreports`
- `crashstore.py` — parse, signature, store. Signature = SHA-256 of kind, `prog:`, the `rip` symbol and the
  top five backtrace symbols (offsets stripped), first 16 hex. Layout:
  `<root>/<device>/<signature>/{first.txt,last.txt,meta.json}` plus `<root>/index.jsonl` (one line per POST).
  At most 500 signatures per device.
- `crashlist.py` — reader: `crashlist.py` (all, newest first), `--unseen` (new or repeated since the last
  `--ack`), `--ack`, `--show <signature>` (latest full report).

Production: `store.fleitec.com` reaches `orientstore.service` (port 8088); `/crash` has to be forwarded from
there to this receiver on 127.0.0.1:8096 (same pattern as the `/bridge/` forwarding).
Sender: `kernel/app/crashd/`. Gate: `tools/crashreport/run.sh` (local receiver, QEMU user network).
