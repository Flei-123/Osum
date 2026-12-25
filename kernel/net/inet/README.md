# kernel/net/inet

IP stack bodies. `kernel/net/inet.fi` keeps the export block and one-line wrappers; bodies live here.

- `inetbase`: shared statics.
- `inetcard`: card/stack allocation, carrier, tx counters, ARP entry reuse.
- `inetarp`: ARP cache and gateway handling.
- `inetsock`: configuration, ports, socket admission and rebind.
- `inetloop`: loopback, connect slots, keep-alive.
- `inetslot`: stale slot cleanup, socket accept/connect/error.
- `inetview`: DHCP get/set, state print, socket accessors.
- `inettx`: drains the stack's output queue; loopback sockets deliver on the calling task instead of waiting for netd.

Gates: `tls12`, `linkrecover`, `ebpf`, `net`.
