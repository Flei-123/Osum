# Video Player (`/bin/vplay`)

Entry point: `kernel/user/vplay.fi` (arguments, main loop, routing of every input to one action). Callers: the Explorer
(`etc/handlers.conf`), the start menu (`assets/apps/vplay.osp`), the taskbar jump list.

## Media engine

All demuxing and decoding comes from the Firn library (`lib/media`); these modules only adapt it to the player.
Never add a decoder or container parser here (`tools/codec` turns red). `/bin/play` uses `vpfile` + `vpdecode`.

| Module | Job |
|---|---|
| `vpfile.fi` | the open file: ranged reads for containers, a mapping for plain audio formats |
| `vpframes.fi` | one video decoder instance (playback and the seek preview each own one) |
| `vpmedia.fi` | the player's interface to a media file (open, timeline, frames, errors) |
| `vpvideo.fi` | video track: decoder and frames in display order |
| `vpdecode.fi` | decoded sound as s16 stereo, channel mapping, tempo |
| `vpaudio.fi` | the audio stream of the system mixer: volume, tempo, clock |
| `vpclock.fi` | playback time: audio clock, wall clock without sound |

## Player UI and controls

| Module | Job |
|---|---|
| `vpplay.fi` | playback state: load, play/pause, seek, frame presentation |
| `vpui.fi` | window contents of a loaded file (normal, fullscreen, mini) |
| `vphome.fi` | screen without a file: open button, errors, recently watched |
| `vpsound.fi` | volume, mute, tempo (speed menu) |
| `vpview.fi` | view mode, hiding of the controls and the pointer, notices |
| `vpinput.fi` | keys, double click, pointer movement (raw window events) |
| `vpopen.fi` | file dialog (path mode of the Explorer picker), drop, recent list (`recentfiles.fi`) |
| `vpresume.fi` | saved positions, `/var/recent/vplay.pos` |
| `vpsession.fi` | media session: media keys and the quick settings card (`mediapub.fi`) |
| `vptracks.fi` | the sound tracks of a film and the switch between them |
| `vpsubs.fi` | subtitle sources (tracks in the film, `.srt`/`.vtt` next to it, picked files) and the current cue |
| `vpsubdraw.fi` | draws the cue over the picture |
| `vpthumb.fi` | preview above the seek bar (time and key frame) |
| `vpoverlay.fi` | the one paint hook over the window: subtitle and preview |
| `vpmenu.fi`, `vplang.fi` | popup "sound and subtitles", track and language names |
| `vpbar.fi`, `vptime.fi`, `vpkeys.fi` | painted symbols, time text, widget keys and actions |
| `vptrace.fi` | serial lines the gates read |

Keys: Space play/pause, Left/Right 10 s, Up/Down volume, M mute, `,`/`.` speed, B next sound track, V next subtitle, F fullscreen (also double click), Esc leave, P mini window on top, O open.
The mini window uses layer `L_FLOAT` and therefore needs the right `window.float` when the program carries an app label.

Window modes (fullscreen, floating, hidden pointer) are shared building blocks in `fuiscene/fsmode.fi`; queues
attach at `vpplay.fi` (engine) and `vpui.fi` (controls). Subtitle text is read and cleaned by `media.subtitle`.

## Gates

- `tools/video`, `tools/bframes`, `tools/codec`: the media engine natively on the host against ffmpeg
  (`tools/vplay/hostgate.sh`, `hostprobe.fi`).
- `tools/vplayui/run.sh`: controls, views, resume, dialog, drop, session.
- `tools/vplay/run.sh`: picture, sound, sync in QEMU.
- `tools/vplaysubs/run.sh`: damaged subtitle files, subtitles, sound tracks, preview in QEMU.
- `tools/hda`: `/bin/play`.
