# lib/net

Osum's own IPv4/TCP stack (kernel profile).

- `stack.fi`: ARP, IPv4, ICMP, UDP and the frame in/out loop (`net_input`, `net_output`, `net_poll`); used by `kernel/net/inet*`.
- `tcp.fi`: TCP state machine, receive ring with hole tracking (`ooo_*`, `OOO_MAX` slots), retransmission timers, SACK, window scaling. Counters via `tcp_stat(ST_*)`; `ST_OOO_FULL` counts islands refused because every hole slot was taken.
- `tcp_out.fi`: output half of the TCP stack (`emit`, `tcp_pull`); `tcp_seg.fi` builds the segment (`seg_build`, `rst_build`); imports `tcp.fi`, never the other way round. Callers of `tcp_pull`: `stack.fi`, `tools/net/blackhole.fi`.
- `bulk.fi`: payload copy and Internet checksum at block speed (`wire.fi` is octet-wise, for header fields).
- `ws.fi`: WebSocket framing.
- `wslink.fi`: WebSocket client over a socket, plain or TLS 1.3. Users: `lib/fv/client.fi`, `kernel/app/jarvisd/jdstream.fi`.

Segments whose source and destination are this machine skip the output queue and the checksum (`stack.net_poll`) and use the 16 KiB local MSS (`tcp.MSS_LOCAL`); only the link path verifies.

Tests: `tools/net/run.sh` (gate `net`: QEMU + virtio-net against Linux, `tc netem` loss in section 9 and reordering in section 9b), `tools/netzplus/run.sh`, `tools/tcporphan/run.sh`.
