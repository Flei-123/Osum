# Wallpaper engine

Own live background for the desktop: still image, slideshow, animated scene, looping video. Modules: `kernel/user/wpe/*`, hook in `kernel/user/desktop.fi` (`wall_paint`, `wall_step`). Gate: `tools/wpe/run.sh`.

## Config `/etc/wpe.conf` (key=value, one per line; settings schema keys `wallpaper.*`)

| key | values | default |
|---|---|---|
| type | image, slides, animated, video | image |
| scene | stars, particles, waves, aurora | stars |
| speed | 10..400 percent | 100 |
| fps | 4..60 | 30 |
| budget | 1..100 percent of one core | 3 |
| battery | 0/1/true/false: pause on battery | 1 |
| interval | seconds between slides | 60 |
| folder | slideshow folder with OSYM pictures (max 480x300) | |
| file | video file (OVID) | |
| sim | battery, covered (gate only) | |

The file is polled every 2 s; a change switches the background without a restart.

## Pause rules (`wpepolicy.fi`)

- a visible window on layer FULL, or a normal window covering at least 90 % of the screen: paused (reason 1)
- energy saver profile: paused (reason 3)
- on battery with `battery=1`: paused (reason 2)
- paused = no frame is rendered, the last picture stays; `wpe: reason N` is logged on every change

## Budget governor

Frame cost is measured with the TSC over 1 s windows (`wpe: stat <frames> <fps> <permille> <reason>`). Above `budget` the frame rate drops by 25 % down to 4 fps, well below it climbs back to `fps`. Sparse scenes (stars, particles) only repaint the changed rectangles through the dirty list (`wpeview.fi`); full-frame scenes (waves, aurora, video) repaint the whole screen.

## Scene interface

A scene exports `init(w, h)`, `paint(x0, y0, x1, y1)` (renders the current state into the desktop buffer) and `step(...)` (sparse) or `prepare(t_ms)` (full frame). Register it in `wpescene.fi` and `wpeconf.fi` (scene word).

## Video format OVID v1

`"OVID"`, u32le width, height, fps, frames, then `frames` raw BGRA frames. Limit 230400 pixels per frame. Playback loops. Decoding H.264/MJPEG through mediad/vplay is not wired yet.

## Store package (category "Hintergruende", id `wallpaper-<name>`)

An opk with `wallpaper.conf` (a `/etc/wpe.conf` fragment, relative `file=`/`folder=` paths inside the package), the assets (OSYM images or an OVID file) and a manifest of kind `wallpaper`. Installing copies the assets to `/usr/share/wallpapers/<name>/` and the Settings page writes the matching `type`/`file`/`folder` keys. The store worker owns the catalog side; this document only fixes the package layout.
