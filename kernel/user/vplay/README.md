# Video Player (`/bin/vplay`)

Entry point: `kernel/user/vplay.fi` (arguments, main loop, routing of every input to one action). Callers: the Explorer
(`etc/handlers.conf`), the start menu (`assets/apps/vplay.osp`), the taskbar jump list.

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
| `vpbar.fi`, `vptime.fi`, `vpkeys.fi` | painted symbols, time text, widget keys and actions |
| `vptrace.fi` | serial lines the gates read |

Keys: Space play/pause, Left/Right 10 s, Up/Down volume, M mute, `,`/`.` speed, F fullscreen (also double click), Esc leave, P mini window on top, O open.
The mini window uses layer `L_FLOAT` and therefore needs the right `window.float` when the program carries an app label.

Window modes (fullscreen, floating, hidden pointer) are shared building blocks in `fuiscene/fsmode.fi`; queues,
subtitles and audio tracks attach at `vpplay.fi` (engine) and `vpui.fi` (controls).

Gates: `tools/vplayui/run.sh` (controls, views, resume, dialog, drop, session), `tools/vplay/run.sh` (picture, sound, sync).
