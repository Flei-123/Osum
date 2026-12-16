# netd — network manager

`/bin/netd` is the only owner of the address of the NIC. The desktop boot starts it
as a supervised service whenever a NIC is present (`nic`), unless the boot word
`nonet` is given or Safe Mode is on.

## Config: `/etc/network.conf`

    mode=dhcp|static|wlan
    ip=a.b.c.d  mask=a.b.c.d  gateway=a.b.c.d  dns1=a.b.c.d  dns2=...  dns3=...

- Missing file = `dhcp`. Broken file (unknown mode, bad address, static without ip) = `dhcp`, reported as `conf=invalid`.
- Old keys are still read: `modus`, `maske`, `gw`, `dns`, value `fest`.
- Unknown keys (lease info written by `/bin/dhcp`) are ignored; in dhcp mode only the mode counts.
- Parser/writer: `lib/netconf/conf.fi` (gate `tools/netconf`). Every writer (Settings page, settingsd bus keys) goes through `lib/netd/netedit.fi` (`set_dhcp`, `set_wlan`, `set_static`, `mode`, `read_static`); nobody spawns `/bin/dhcp` any more, netd applies a changed file within a second.
- The lease record of the client lives in `/run/net.lease`, never in `/etc/network.conf`.

## Behaviour

- `dhcp`/`wlan`: netd keeps `/bin/dhcp daemon` alive (restart gap 5 s). The client handles lease renewal and link changes.
- `static`: netd stops the client, sets the address, writes `/etc/resolv.conf` (dns1..3) and re-applies it after link-up, uplink change or when the kernel address differs.
- The file is polled once per second; a change of mode or of static values is applied at once.
- No NIC in the kernel (Safe Mode, no hardware): state `off`, polled every 5 s.
- Kernel: without `nip=` the stack starts on the link-local placeholder 169.254.10.1/16; `nip=` stays an override.

## Status: `/run/net.state` (`netd status` prints it)

    state=off|nolink|addressing|online|local|failed
    mode= conf=ok|missing|invalid link=0|1 ip= mask= gateway= reason=

`wlan` additionally needs a usable saved network (`/etc/wlan.conf` with an SSID and a password of 8..63 characters): without it and without any other address the state is `failed` with reason `wlan-needs-password`; a uplink generation change (standby, other AP) restarts the client.

`local` = link-local only after 30 s without lease; `failed` reasons: `no-client`, `set-failed`.

## Readers: `lib/netd/netstatus.fi`

`netstatus.load()` parses `/run/net.state` (`phase`, `address`, `mask`, `gateway`, `link`, `mode_is`, `needs_password`, `raw_text`). `netstatus.ui_state(kernel_state)` returns the kernel link state (0 no carrier, 1 no address, 2 no route, 3 online) corrected by netd: `nolink` is 0, and while netd is `addressing` or `failed` without a real (non link-local) address the UI shows 1 instead of 2. Without a state file the kernel value is returned unchanged. Consumers: `qsnet` (control center), `jarvisd` diagnose; taskbar `tbstatus` and `glogin` still read the kernel value.

## Modules

`lib/netd/{kernelnet,confile,state,netphase,netstatus,child,resolv,netedit}.fi`, `lib/netconf/addr.fi` (link-local test shared with the kernel), `kernel/user/netdwlan.fi`, program `kernel/user/netd.fi`, boot word group `kernel/lib/modes/words_net.fi`.

## Wi-Fi profiles: `/etc/wlan.profiles`

`/etc/wlan.conf` stays the single active network (`ssid`/`psk`, the kernel contract). Saved networks live in `/etc/wlan.profiles` (mode 0600, handed to the user at login): one tab separated line per profile `P<TAB>auto<TAB>ssid<TAB>psk`, at most 16, plus an optional `H<TAB>1` line (hold, written by Disconnect). Parser/table: `lib/wlanprof/profiles.fi` (gate `tools/wlanprof`), file access and activation: `kernel/user/wlanprofstore.fi`. The active network of an old install is adopted as profile on the first load.

- Control center (`qsnet`): connect new network (`connect_new`), connect a saved one (`activate`), per profile auto-connect flag, Forget, Disconnect (clears wlan.conf and sets hold).
- netd (`netdwlan.auto_pick`, every 10 s while there is no real address): if the active network is not in the scan and hold is off, it activates the strongest visible profile with the auto flag. Any later connect clears hold.
