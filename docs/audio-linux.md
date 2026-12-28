# Audio for Linux-ABI programs and the per-app mixer

## The one way to sound

```
libpulse client (glibc or musl: pacat, mpv, SDL3, Firefox) ---+
ALSA program -> alsa-lib -> alsa-pulse plugin ----------------+--> /var/run/pulse/native
                                                                     /bin/pulsed (kernel/app/pulsed)
                                                                     one kernel mixer stream per client stream
Native OrientOS programs ------------------------------------------> AUDOPEN / AUDSEND (lib/audio)
```

- Kernel: HD-Audio / AC97 driver (`kernel/drv/snd`), one software mixer (`kernel/drv/snd/mix.fi`): streams with own rate, volume, mute and pid, polyphase windowed-sinc resampling for streams whose rate differs from the device (`lib/audiodsp/resamp.fi`, 48 taps, normalised gain; same-rate streams are copied bit-exactly), 16 bit stereo mix, clip counter. Gate `audiodsp` (host): THD+N / aliasing numbers.
- Syscalls (Osum numbers, reachable from Linux-ABI processes too): `AUDGET 1850`, `AUDSET 1851`, `AUDWRITE 1852` (master stream, gated by `audio.play`), `AUDOPEN 1853` (new mixer stream), `AUDSEND 1854`, `AUDREAD 1855` (microphone). `AUDOPEN` and `AUDREAD` accept a client pid from a server that may act for it.
- No `/dev/snd` and no ALSA ioctls: a program that opens the hardware directly has no sound.

## Decision

- One mixer in the kernel stays the single place where per-app volume, mute and level live (it already owns the PCM data, so it is the only place that can meter and attenuate per stream without a copy).
- Linux programs speak the PulseAudio native protocol to `/bin/pulsed`. It is what libpulse, cubeb, SDL, mpv and the `alsa-pulse` plugin already speak, so no program needs a patched library.
- Own server instead of `pipewire-pulse` / `pulseaudio` with an output module: both bring their own mixer, resampler and device model (volume would live twice), and need D-Bus/udev/plugin loading that OrientOS does not provide yet; the protocol subset a client uses fits in a few small modules.
- Not offered: shared-memory transport, sample cache, modules, several devices.
- A pre-server `libasound.so.2` replacement for Firefox (`lib/alsa`) is gone; Firefox plays through Alpine's `libpulse` like every other client. A Firefox pack built before that has no `libpulse` and no sound until the current pack is unpacked.

## Per-stream model (kernel)

- 8 streams (was 4). Fields per stream: pid (owner process, 0 = system sounds), volume 0..100, mute, rate, peak since last read, frames written, underruns, free space.
- Query: `AUDGET` with field `0x1000 + slot * 16 + kind`; kinds: 0 used, 1 pid, 2 volume, 3 muted, 4 rate, 5 peak (post volume, 16 bit magnitude, reading resets it), 6 frames written, 7 underruns, 8 free space (frames), 9 buffer size (frames).
- Set: `AUDSET AS_SVOL (slot << 8 | pct)`, `AUDSET AS_SMUTE (slot << 8 | 0/1)`. Library: `lib/audio/appmix.fi` (`audio.appmix`).
- Gate: `tools/audmixer/run.sh` (QEMU, HDA): per-stream gain, mute, peak, pid, eight streams, ninth refused, close frees the slot.

## UI

- Settings -> Sound lists every open stream with name (process name, or the first non-loader word of the command line for musl programs), a volume slider and a mute toggle (`kernel/user/setmixer.fi`, keys 1200..1217). Refresh once per second while the page is open.
- Quick settings panel (`kernel/user/qsmix.fi`, model `kernel/user/mixrows.fi` shared with the Settings page): one row per open stream under the volume slider with mute glyph, name, peak meter (`SI_PEAK`, polled every 200 ms while rows exist) and a volume slider; no stream, no row. Gate `tools/qsmix/run.sh`.
- Not done: output device choice (only one device exists today).

## YouTube at the HP: what is known

- Sound: Firefox reaches `/bin/pulsed` through `libpulse` (QEMU, device start path); not proven on a real device.
- Codecs: no H.264/AAC decoder in the package; YouTube asks `itag=18` (H.264) first and the player stalls. Software VP9/AV1 decode is CPU heavy on the HP (fan).
- Earlier measurement (report 20261128-190806): wayd about 80 % CPU for 13 s while the page builds (software WebRender), then Firefox idle because no data flows after the first `200`. A CPU profile during real playback is missing because the video never starts.
- Levers, cheapest first: (1) make YouTube pick VP9/AV1 instead of the missing H.264 (`media.mp4.enabled=false` style prefs, check with a `MediaSource.isTypeSupported` probe page); (2) 720p / 30 fps default via extension-less user.js prefs where they exist; (3) hardware decode needs the Intel GPU work (roadmap r3), not now.
- How to measure at the HP once a video plays: `/bin/ps` twice, 30 s apart, subtract the TICKS columns; the largest delta is the process that eats the CPU.

## Rights (r792)

- `AUDOPEN` and `AUDSEND` need `audio.play` for a labelled app (like `AUDWRITE`); the person's own tools (no `app:` label) are never gated.
- `AUDSET` on a mixer slot (`AS_SVOL`, `AS_SMUTE`, `AS_CLOSE`, `AS_END`) and `AUDSEND` into a slot are refused with `EACCES` for a labelled app unless the slot belongs to the same process (owner pid). Settings and the quick settings panel run unlabelled and keep control of every slot.
- Firefox declares `perm=net,audio.play` in `assets/apps/firefox.osp/INFO` (`audio.play` is auto-granted from a signed source).
- Gate: `tools/audrights/run.sh` (QEMU HDA, labelled probe child, counter-proof run on the old kernel).

## Firefox

- `tools/linuxapps/prep-firefox.sh` adds Alpine's `libpulse` to the bundle (`mkpack.sh` refuses a pack without it). `libxul` also links the whole `snd_seq_*` API, which the unmodified Alpine `libasound` provides.
- Gate: `tools/fxaudio/run.sh <workdir>`: real Firefox started like on a device (`xfx start`, wayd, uid 1000) plays Opus/WebM and AAC/MP4 through MediaSource; kernel mixer stream with a firefox pid and peak > 0, both positions advance, 440 Hz tone in the QEMU HDA capture; counter-proof without `pulsed`.
- An update cut off by a freeze or power loss leaves the old Firefox running while the Store already shows the new version. `stored`'s auto update detects this (`xfxpack.unfinished`) and finishes the pack (Firefox and Linux runtimes alike); gate `tools/storexfx/run.sh`.
