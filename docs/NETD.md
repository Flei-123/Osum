# netd — network manager

`/bin/netd` is the only owner of the address of the NIC. The desktop boot starts it
as a supervised service whenever a NIC is present (`nic`), unless the boot word
`net=off` is given or Safe Mode is on.

## Config: `/etc/network.conf`

    mode=dhcp|static|wlan
    ip=a.b.c.d  mask=a.b.c.d  gateway=a.b.c.d  dns1=a.b.c.d  dns2=...  dns3=...

- Missing file = `dhcp`. Broken file (unknown mode, bad address, static without ip) = `dhcp`, reported as `conf=invalid`.
- Old keys are still read: `modus`, `maske`, `gw`, `dns`, value `fest`.
- Unknown keys (lease info written by `/bin/dhcp`) are ignored; in dhcp mode only the mode counts.
- Parser/writer: `lib/netconf/conf.fi` (gate `tools/netconf`).

## Behaviour

- `dhcp`/`wlan`: netd keeps `/bin/dhcp dauer` alive (restart gap 5 s). The client handles lease renewal and link changes.
- `static`: netd stops the client, sets the address, writes `/etc/resolv.conf` (dns1..3) and re-applies it after link-up, uplink change or when the kernel address differs.
- The file is polled once per second; a change of mode or of static values is applied at once.
- No NIC in the kernel (Safe Mode, no hardware): state `off`, polled every 5 s.
- Kernel: without `nip=` the stack starts on the link-local placeholder 169.254.10.1/16; `nip=` stays an override.

## Status: `/run/net.state` (`netd status` prints it)

    state=off|nolink|addressing|online|local|failed
    mode= conf=ok|missing|invalid link=0|1 ip= mask= gateway= reason=

`local` = link-local only after 30 s without lease; `failed` reasons: `no-client`, `set-failed`.

## Modules

`lib/netd/{kernelnet,confile,state,child,resolv}.fi`, program `kernel/user/netd.fi`, boot word group `kernel/lib/modes/words_net.fi`.
