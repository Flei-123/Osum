# CAST -- wireless screen transfer

## Feasibility (honest)

| Way | Verdict |
|---|---|
| Miracast / Wi-Fi Direct | Needs P2P in the WLAN driver (Intel 8265, iwlwifi mvm P2P ops) plus RTSP/HDCP-free H.264 TS. Not built, not testable at the HP. Roadmap. |
| AirPlay / Google Cast | Proprietary handshakes, DRM-ish pairing. Not planned. |
| MJPEG over HTTP (`multipart/x-mixed-replace`) | Plays in every browser and in VLC (`http://<ip>:8554/stream.mjpg`), no pairing, works on any LAN. The sender reuses the screen grab (SYS_OSUM_SHOT) and the existing JPEG encoder. **Built.** |
| mDNS / DNS-SD | Needs IGMP join and a multicast MAC filter in the NIC drivers; the kernel has no multicast receive. Replaced for now by a UDP broadcast announce (`ORCAST1`, port 5354). Roadmap. |

Smallest honest path: MJPEG over HTTP + UDP broadcast announce + a receiver that decodes the same stream.

## Parts

- `kernel/app/castd.fi` -- sender. Serves `/` (viewer page), `/stream.mjpg`, `/frame.jpg`, `/status` on port 8554. Source: the screen (root only, needs the screenshot right) or `-t WxH` test pattern. Options `-p port -q quality -w max_width -f fps -t WxH -F freeze_after -a announce_ip -n name`; query `?w=&q=&fps=`. Unchanged screen is not re-encoded; the last frame is repeated every second as keepalive.
- `kernel/user/castrecv.fi` -- receiver core (headless): `castrecv <ipv4> <port> [-n frames] [-i max_ms]`. Parses the multipart stream, decodes with `jpeg`, prints sample pixels per frame, detects a frozen stream (no frame for 2 s) and recovery.
- `lib/cast/*` -- wire format (`cwire`), multipart parser (`cparts`), announce datagram (`cdiscover`), stall detector (`cstall`), box scaler (`cscale`), test pattern (`cpattern`), screen grab (`cscreen`), clock, text helpers.
- Announce datagram: `ORCAST1 <port> <w>x<h> <name>\n` to UDP 5354 (broadcast by default, `-a` for unicast).

## Gates

- `bash tools/cast/hostrun.sh` -- library checks on the host (35 checks).
- `bash tools/cast/run.sh` -- two QEMU machines: sender pixels vs pattern (PIL), frame interval, `/frame.jpg`, page, 404/POST refusal, freeze counter-proof (`-F 5`), scaling 1280x720 -> 960x540, announce datagram, receiver pixel samples vs source, receiver frozen/live-again detection.

## Not done

- Window receiver (fUi full-screen image), Quick Settings tile "Cast", Settings page with discovery list.
- Real screen source in the desktop (gate uses the test pattern; `castd` without `-t` uses the same grab as `jarvisd`).
- Miracast, handset as receiver, mDNS.
