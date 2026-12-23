# tools/lkpi80211

Gates for the linuxkpi-802.11 shim (`compat/linuxkpi`, plan and status in `docs/LINUXKPI-80211.md`) and the Wi-Fi driver packages built on it.

| Script | Gate | What it checks |
|---|---|---|
| `run.sh` | `lkpi80211` | op planner, mac80211 object layer and shim runtime on the host (fake driver, mutants); a zero kernel clock read must not move the shim clock, one op must start a pending driver restart, `drvhw.clock_ns` must not use the bound module context |
| `qemu.sh` | `lkpilink` | fake radio module through the shim in QEMU: scan, auth, WPA2, DHCP, ping; counter-proofs; link state in `/proc/wlan` (radio line, `conn` line with SSID and signal, the driver's own MAC) and immediate leave after a failed join |
| `unload.sh` | `lkpiunload` | `drvctl unload` of a Wi-Fi package with a live link must not crash, ten unload/load cycles must all rebind the radio (C-entry-point cells released); counter-proofs on kernels without either fix |
| `iwl.sh`, `ax201.sh`, `w4.sh` | `lkpiiwl`, `lkpiax201`, `lkpi80211w4` | iwlwifi (AX201 / 8265) builds, pins and QEMU probes, tree probe; `iwl.sh` also runs the AP's group rekey through the real driver (word `fakerekey`: handshake, MIC check, ping after the new key; green on the old shim too, see docs section 10) and restarts the driver after the firmware error of the bad-join VM (`restart attempt N rc 0`) |
| `iwlswap.sh` | `lkpiiwlswap` | hot swap of the REAL iwlwifi package on the fake NIC with a live link: unload + load, then unload + remove + install + load; kernel alive, no "a command is already active", ping after every step |
| `rtw89.sh`, `rtw89-qemu.sh` | `lkpirtw89`, `lkpirtw89q` | rtw89 (RTL8852BE, Lenovo): pins, allocation sizes, closure, package, QEMU load probe |

Entry points: `tools/qa/gates.sh --only <gate> --run`. Support files: `host.fi`, `dump.fi`, `kcheck.fi`, `linkcmd.py`, `synccheck.py`, `hpab/` (host-side helpers of `run.sh`).
The shim, runtime and heap mutants of `run.sh` run under `timeout 60`: a mutant that corrupts memory may spin (`pageref` loops in the devres list, on the
old main too), and a killed mutant counts as rejected. Scenario gates need `qemu-system-x86_64`; `LKPI_UNLOAD_*` variables of `unload.sh` are described in its header.

## Reading the rtw89 diagnostics on a device

The live shell has no pipes: `/bin/cat /proc/wlan`, then `/bin/grep lkpi /proc/klog` (plain `grep`, no `-i`). At most 12 reports are logged (`lkpi: diag #<n> <event>`, events `scan-start`, `scan-tick`, `scan-done`, `scan-abort`), each a few short lines (sources: `shim/src/wifi_diag.c`, `shim/driver/rtw_diag.c`; driver messages come from `shim/driver/rtw_debug.c`).

| Line | Meaning |
|---|---|
| `st= if= sc=` / `irq p= h= t=` / `napi run= poll= work=` | shim state; polled ISR, handler and thread calls; NAPI runs, polls and frames handled |
| `rx up= q= drop= take= got=` | frames the driver handed up, queued, dropped, `rx_take` calls, frames delivered to the stack |
| `frm bcn= prb= mgmt= ctl= data= short= cpf=` | census of the frames handed to the OS wlan stack by 802.11 class (`short` = under 2 bytes, `cpf` = copy failures); `lkpi: rxf b\|m\|d len= f= sg= fl= <hex>` prints the first 4 beacons/probe responses (`b`); management (`m`) and data (`d`) frames, 8 each, are printed only once a join target is set and only when the AP sent them (auth/assoc answers, EAPOL, DHCP), a new target resets that budget; each line has frequency, signal, rx flags and the first 20 bytes (control frames are only counted) |
| `tx sent= rcfail= ack= nack=` | frames the OS stack handed to the radio, `ops->tx` failures, completions with / without `IEEE80211_TX_STAT_ACK`; `lkpi: txf rc= len= <hex>` shows the first 12 frames sent (auth, assoc, EAPOL, DHCP), `lkpi: txs ack= len= <hex>` the first 12 completions. Auth sent but `ack=0` means the AP never heard us (TX path or antenna), `ack=1` without a reply frame (`rxf m`) means the answer is lost on RX |
| `txd n= rt= fl= big=a/b/c q=` | one line each time the number of completed data frames doubles (16, 32, 64, ...): all, repeated by the radio (`rt`), never acknowledged (`fl`); `big` = frames of 1000 bytes or more (all / repeated / failed); `q` = deepest software TX queue (frames the driver had not taken yet). `rt` or `fl` growing with `big` means the radio repeats long frames; `q` above 1 means the driver does not drain its queue; `lkpi: txd bad len= ack= cnt= rate= fl=` lists the first 8 big frames that were repeated or lost with the TX rate index and flags of the last attempt |
| `AP caps ht= vht= nss= rates=0x.. ch=` | what the shim told the driver about the access point when the station entered ASSOC (the rate firmware plans from it): HT / VHT seen, spatial streams, common rate bitmap, channel. `no AP capabilities seen, legacy peer` = no beacon, probe response or association response of that BSSID was recorded, so the firmware plans for an 802.11a/g peer |
| `scan n= rc= ch= done= abort=` | `hw_scan` calls, its return code, channels in the request, scan-done upcalls |
| `rtw fl= sc= ab= last= vif= h2c= c2h=` | `rtwdev->flags` (bit 0 POWERON, 1 DMAC, 2 CMAC0, 4 FW_RDY, 5 RUNNING, 6 PROBE_DONE, 10 NAPI_RUNNING, 11 LEISURE_PS, 13 INACTIVE_PS, 15 SER_HANDLING, 18 CHANGING_INTERFACE, 19 HW_RFKILL_STATE), scan state, firmware command counters |
| `ring wp/rp/hw rxq= rpq= cmd=` | host write/read pointer and hardware index per ring; `rxq` hw must move while a scan runs |
| `chan= pri= band= bw= fa cck= ofdm= tot=` | channel the radio sits on and the PHY's false-alarm counters |

Beacons counted in `frm` but `nets=0` in `/proc/wlan` means the frames reach the stack and are rejected there: check the frame tail (rtw89 sets `RX_INCLUDES_FCS`, the shim strips the 4 FCS bytes in `ieee80211_rx_napi` like mac80211; without that every beacon looks truncated to `lib/wlan/beacon.fi`). The `fa` counters of the `chan=` line are only the driver's cached CCX result (updated by the 2 s track work, which skips scans), so zeros there do NOT mean a deaf radio.

Reading: `ch=0` means an empty channel list (regulatory); `rxq` hw index static means no RX DMA; hw index moves but `napi work=0` means NAPI/driver drops; `rx up>0` with `got=0` means the glue; `fl` without bit 5 (RUNNING) or 4 (FW_RDY) means the core never started.

Swapping a rebuilt rtw89 package on a running device (no reflash): build it signed with the release key, `OSUM_MODULE_SEED=$(python3 tools/module/signkey.py seed release) /root/jarvis/bin/heavy bash compat/linuxkpi/rtwpkg.sh /srv/store/belege/<dir>` (the firmware stays in `/lib/firmware`), then on the device `/bin/fetch -o /tmp/<new dir>/lkpi-rtw89/<file> https://store.fleitec.com/belege/<dir>/lkpi-rtw89/<file>` for `driver.inf`, `driver.inf.sig`, `linuxkpiwifi.omod`, `rtw89.omod` (compare `fetch: bodysha` with `sha256sum`), and one call each: `/bin/drvctl unload lkpi-rtw89`, `remove lkpi-rtw89`, `install /tmp/<new dir>/lkpi-rtw89`, `load lkpi-rtw89` (answer `bound=1`). An installed package stays active after a reboot, so swap again if the stick restarts.

Hot swap (`drvctl unload`, `remove`, `install`, `load`, see `docs/DRIVER-STORE.md`) of a Wi-Fi package is only safe on a kernel with `lkwifi.release_owner` (main 371050a01 or later); older kernels panic in `lkwifi.invoke` (Lenovo, 11.12.2026, gate `lkpiunload`).
