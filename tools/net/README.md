# tools/net

Gates for Osum's own IPv4/TCP stack (`lib/net/`).

- `run.sh` (gate `net`): QEMU + virtio-net against Linux; `bridge.c`, `echosrv.py`, `udpprobe.py` are its host helpers.
- `blackhole.sh` + `blackhole.fi` (gate `netblackhole`, host only): a peer offers MSS 1460, every segment then
  vanishes without ICMP; after the second RTO the resent segment must carry at most 1024 B
  (`BLACKHOLE_SHIFT`/`BLACKHOLE_MSS` in `lib/net/tcp.fi`). A counter-check build without the fallback must fail.
