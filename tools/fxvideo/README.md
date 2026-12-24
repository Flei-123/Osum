# tools/fxvideo

Gate: real Firefox plays an H.264 (High profile) MP4 in the Osum guest under QEMU, decoded the Linux way by the system `libavcodec.so.62`
(Firefox's own FFVPX only knows VP8/VP9; H.264 is `dlopen`ed from ffmpeg).

- `run.sh <workdir from prep-firefox.sh>`: builds a 100-frame test MP4, boots the bundle, checks metadata, no media error, frames counted by the page
  (`getVideoPlaybackQuality`), playback speed (fps, floor `FXV_MIN_FPS`), and a counter-proof run without libavcodec (must fail with a media error).
- `guest.sh`: guest script (headless Firefox + a `<video>` page that prints `FXV ...` lines).
- Cause it guards: the bundle file list comes from an strace of `firefox --version`, which never touches dlopen'ed libraries. `tools/linuxapps/mkroot.py --libs-of`
  adds a library plus its DT_NEEDED closure; `prep-firefox.sh` uses it for libavcodec. An old workdir needs the delta appended (or a new prep).
- Related: `tools/fxaudio` (WebAudio through libpulse and `/bin/pulsed`), `tools/linuxapps`.
