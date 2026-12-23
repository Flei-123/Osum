# vplay engine

Media core of the video player (`/bin/vplay`) and of `/bin/play`. All demuxing and decoding comes from the Firn
library (`lib/media`); this folder only adapts it to the player. Never add a decoder or container parser here.

| File | Task |
|---|---|
| `vpfile.fi` | the open file: ranged reads for containers, a mapping for plain audio formats |
| `vpmedia.fi` | the player's interface to a media file (open, timeline, frames, errors) |
| `vpvideo.fi` | video track: decoder and frames in display order |
| `vpsound.fi` | decoded sound as s16 stereo, channel mapping, tempo |
| `vpaudio.fi` | the audio stream of the system mixer: volume, tempo, clock |
| `vpclock.fi` | playback time: audio clock, wall clock without sound |
| `vpbar.fi` | control bar (UI) |

Callers: `kernel/user/vplay.fi` (window), `kernel/user/play.fi` (command line, `vpfile` + `vpsound`).

Gates: `tools/video`, `tools/bframes`, `tools/codec` run this core natively on the host against ffmpeg
(`tools/vplay/hostgate.sh`, `hostprobe.fi`); `tools/vplay/run.sh` drives the window in QEMU; `tools/hda` covers `/bin/play`.
