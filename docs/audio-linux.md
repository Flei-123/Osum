# Audio for Linux-ABI programs and the per-app mixer

## State before this work

- Kernel: HD-Audio / AC97 driver (`kernel/drv/snd`), one software mixer (`kernel/drv/snd/mix.fi`): streams with own rate, volume, mute and pid, polyphase windowed-sinc resampling for streams whose rate differs from the device (`lib/audiodsp/resamp.fi`, 48 taps, normalised gain; same-rate streams are copied bit-exactly), 16 bit stereo mix, clip counter. The libasound shim converts float with round-to-nearest and TPDF dither (`lib/audiodsp/quant.fi`). Gate `audiodsp` (host): THD+N / aliasing numbers against the old linear path.
- Syscalls (Osum numbers, reachable from Linux-ABI processes too): `AUDGET 1850`, `AUDSET 1851`, `AUDWRITE 1852` (master stream, gated by `audio.play`), `AUDOPEN 1853` (new mixer stream), `AUDSEND 1854`, `AUDREAD 1855` (microphone).
- No `/dev/snd`, no ALSA ioctls, no PulseAudio / PipeWire socket. The Alpine Firefox bundle has `libasound.so.2` (cubeb-alsa) and no `libpulse` in the image; cubeb tries pulse first, then alsa.
- The Firn audio hub (`audio.hub`: devices, default + pin, per-app volume/mute, mic users) only fed the tray texts; nothing registered streams in it.

## Decision

- One mixer in the kernel stays the single place where per-app volume, mute and level live (it already owns the PCM data, so it is the only place that can meter and attenuate per stream without a copy).
- Linux programs get sound through a `libasound.so.2` replacement written in Firn (`lib/alsa`, built with `firnc --shared`): the 34 symbols cubeb-alsa loads with `dlsym`, mapped to `AUDOPEN` / `AUDSEND`. Smallest working path: no new kernel device node, no ioctl emulation, no daemon.
- A PulseAudio native-protocol server (for apps that only know libpulse) and `/dev/snd` emulation are NOT built. Revisit when an app that needs them is on the list.

## Per-stream model (kernel)

- 8 streams (was 4). Fields per stream: pid (owner process, 0 = system sounds), volume 0..100, mute, rate, peak since last read, frames written, underruns, free space.
- Query: `AUDGET` with field `0x1000 + slot * 16 + kind`; kinds: 0 used, 1 pid, 2 volume, 3 muted, 4 rate, 5 peak (post volume, 16 bit magnitude, reading resets it), 6 frames written, 7 underruns, 8 free space (frames), 9 buffer size (frames).
- Set: `AUDSET AS_SVOL (slot << 8 | pct)`, `AUDSET AS_SMUTE (slot << 8 | 0/1)`. Library: `lib/audio/appmix.fi` (`audio.appmix`).
- Gate: `tools/audmixer/run.sh` (QEMU, HDA): per-stream gain, mute, peak, pid, eight streams, ninth refused, close frees the slot.

## UI

- Settings -> Sound lists every open stream with name (process name, or the first non-loader word of the command line for musl programs), a volume slider and a mute toggle (`kernel/user/setmixer.fi`, keys 1200..1217). Refresh once per second while the page is open.
- Quick settings panel (`kernel/user/qsmix.fi`, model `kernel/user/mixrows.fi` shared with the Settings page): one row per open stream under the volume slider with mute glyph, name, peak meter (`SI_PEAK`, polled every 200 ms while rows exist) and a volume slider; no stream, no row. Gate `tools/qsmix/run.sh`.
- Not done: output device choice (only one device exists today).

## ALSA shim semantics (`lib/alsa`)

- `snd_pcm_open("default")` playback only; capture returns -ENODEV. Opening fails with -ENODEV when the kernel has no audio device.
- `snd_pcm_set_params`: formats S16_LE and FLOAT_LE, 1..8 channels (first two are played, mono is duplicated), 8..192 kHz; opens one kernel stream at the stream rate (the kernel resamples) and a periodic timerfd (period = buffer / 4, at least 5 ms) used as the poll descriptor.
- `avail_update` = ALSA buffer size minus frames queued in the kernel stream, so latency stays at the size the client asked for; `delay` = queued frames; `writei` converts to s16 stereo and never queues more than `avail`.
- `pause` stops feeding (what is already queued still plays, up to the requested latency); `drain` ends the stream (kernel plays the rest); `close` ends it too.
- `snd_config` is a function symbol, only so that `dlsym` resolves; cubeb reads it as a non-null pointer and the config calls return "not found".
- Gate: `tools/alsashim/run.sh <prep-firefox workdir>` (QEMU HDA + wav capture): a cubeb-style client plays a float sine, kernel counters and the captured wav are checked, a mutant with a slow period must fail.
- `tools/linuxapps/prep-firefox.sh` now replaces the Alpine `libasound.so.2.0.0` by the shim in new workdirs. An existing workdir / published Firefox pack has to be rebuilt to carry it.

## YouTube at the HP: what is known

- No sound before: no audio backend for Firefox. Fixed in principle by the shim; not yet proven with the real Firefox on QEMU or the HP.
- Codecs: no H.264/AAC decoder in the package; YouTube asks `itag=18` (H.264) first and the player stalls. Software VP9/AV1 decode is CPU heavy on the HP (fan).
- Earlier measurement (report 20261128-190806): wayd about 80 % CPU for 13 s while the page builds (software WebRender), then Firefox idle because no data flows after the first `200`. A CPU profile during real playback is missing because the video never starts.
- Levers, cheapest first: (1) make YouTube pick VP9/AV1 instead of the missing H.264 (`media.mp4.enabled=false` style prefs, check with a `MediaSource.isTypeSupported` probe page); (2) 720p / 30 fps default via extension-less user.js prefs where they exist; (3) hardware decode needs the Intel GPU work (roadmap r3), not now.
- How to measure at the HP once a video plays: `/bin/ps` twice, 30 s apart, subtract the TICKS columns; the largest delta is the process that eats the CPU.

## Rights (r792)

- `AUDOPEN` and `AUDSEND` need `audio.play` for a labelled app (like `AUDWRITE`); the person's own tools (no `app:` label) are never gated.
- `AUDSET` on a mixer slot (`AS_SVOL`, `AS_SMUTE`, `AS_CLOSE`, `AS_END`) and `AUDSEND` into a slot are refused with `EACCES` for a labelled app unless the slot belongs to the same process (owner pid). Settings and the quick settings panel run unlabelled and keep control of every slot.
- Firefox declares `perm=net,audio.play` in `assets/apps/firefox.osp/INFO` (`audio.play` is auto-granted from a signed source).
- Gate: `tools/audrights/run.sh` (QEMU HDA, labelled probe child, counter-proof run on the old kernel).

## libxul links the whole snd_seq/snd_midi API

- The Alpine `libxul.so` imports 65 `snd_seq_*` / `snd_midi_*` symbols directly (WebMIDI). Without them the dynamic loader refuses `libxul.so` ("snd_seq_poll_descriptors: symbol not found") and Firefox does not start at all. `lib/alsa/seqstub.fi` exports them as stubs (open fails with `-ENODEV`, so Firefox sees no MIDI). `tools/fxaudio/run.sh` checks that every `snd_*` symbol of the packaged `libxul.so` is exported by the shim.
- Gate: `tools/fxaudio/run.sh <workdir>`: real Firefox plays a WebAudio sine from a `data:` page; kernel mixer stream with a firefox pid, peak > 0, 8 s of frames, 440 Hz tone in the QEMU HDA capture; counter-proof with the Alpine libasound (no stream, silent capture).
