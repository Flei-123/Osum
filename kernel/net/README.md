# kernel/net

Kernel network layer: device registry and uplink choice, the IP stack front (`inet/`), Wi-Fi glue,
diagnostics and policy modules. `inet/` has its own README.

## Wi-Fi data path (`wlan_*`)

```
stack (inet) -> netdev.tx_frame -> wlan_port -> wlan_net (TX queue, 32 slots)
                                                   |
        wlan_link.task_body -> wlan_auto.pump -> wlan_pump.pump_tx -> connect.data_send
                                              -> wlan_pump.pump_rx <- connect.data_receive
                                                   |
                          lib/wlan/iwl_cmdq.fi  (data queue, 32 slots, RX ring, notification queue)
```

- `wlan_link.fi` owns the task loop and wires/unwires the uplink. Entry point: `task_body`.
- `wlan_auto.fi` owns the driver lifecycle (attach, join, scan, link watch, recovery); `pump` hands one
  turn to `wlan_pump.fi`, which moves frames and owns the frame buffers and the `txfull`/`amsdu`/`echo`
  counters shown in `/proc/wlan`.
- `wlan_net.fi` is the queue pair between the stack and the Wi-Fi task (lock: `L_WLQ` via `wlan_port.fi`).
- `wlan_eaprelay.fi` is the 802.1X hook of the join: one-slot mailbox to the user-space supplicant
  `/bin/eapd` (syscalls 1323/1324 in `kernel/sys/syseap.fi`), 10 s per round trip, stale answers refused.
- `wlan_addba.fi` keeps ADDBA declines that met a full TX queue and resends them first.
- `wlan_diag.fi` renders the `diag:` lines (including `diag: dq ... blocked= scanned= peak=`).
- TX queue depth: a frame leaves the data queue only when the firmware's TX response is read from the
  RX ring. `iwl_cmdq.note_stall` reclaims responses that sit behind frames the full notification queue
  cannot take; counters `blocked` (stalls with frames in flight), `scanned` (responses reclaimed ahead),
  `peak` (most frames in flight).
- RX aggregation is not supported: the driver sends no immediate-BA setup to the firmware and has no
  reorder buffer, so every ADDBA request is declined (status 37).

## Tests and gates

- `tools/wlan/bulk.sh` (gate `wlan-bulk`): 1 MiB download through the fake AP with loss, reordering,
  A-MSDU, ADDBA and lagging TX responses; checks `txfull`, queue peak and the stall counters.
- `tools/wlan/nic.sh`, `tools/wlan/auto.sh`: driver and link gates. `tools/net/run.sh`: TCP gate.
