# pulsed: the sound server of OrientOS

`/bin/pulsed` speaks the PulseAudio native protocol (server protocol version 32) on `/var/run/pulse/native`, the
system socket every libpulse tries without any setting. ALSA programs reach the same socket through the
`alsa-pulse` plugin of their distribution. Each client stream is one stream of the kernel mixer, so per-app
volume, mute and level meters stay in `kernel/drv/snd/mix.fi`. Background: `docs/audio-linux.md`.

Entry point: `kernel/app/pulsed.fi` (socket, poll loop). Started by init (`SYSTEM_SERVICES` in
`kernel/user/init.fi`); built by `tools/usbimg/build.sh` (`APPS`).

| file | job |
|---|---|
| `paconst.fi` | protocol numbers |
| `paread.fi`, `pawrite.fi` | tagstruct reader and writer |
| `paconn.fi` | connections, framing, output queue, replies, subscribe events |
| `pacmd.fi` | handshake and command dispatch |
| `pacreate.fi` | create playback / record stream |
| `pastream.fi` | commands on a stream (cork, drain, flush, latency, buffer attributes) |
| `paquery.fi`, `painfo.fi` | introspection, device volume |
| `paspec.fi` | sample spec / format list of a request |
| `paplay.fi`, `parec.fi` | playback and record streams |
| `pabuffer.fi` | granted buffer attributes (latency) |
| `paconv.fi`, `pavol.fi` | sample format conversion, cubic volume mapping |
| `paaudio.fi` | Osum audio calls (faked by the host test) |
| `pasys.fi` | Linux system calls |

Rules:
- A stream is opened in the kernel with the client's pid (`SO_PEERCRED`): the client's `audio.play` / `mic`
  grant applies and the mixer shows the client, not the server.
- Not offered: shared-memory transport (never negotiated), upload/sample cache, modules, several devices,
  source volume, seeking inside the playback buffer (data is appended).

Gates: `tools/pulse/host.sh` (server on the host with a fake mixer, real libpulse clients, seconds),
`tools/pulse/run.sh` (OrientOS in QEMU, HDA capture).
