# livepicture

Gate for the live picture of jarvisd (`docs/BRIDGE.md`, section "Live picture").

- `run.sh`: one QEMU guest with a real jarvisd; its picture stream is decoded by ffmpeg and compared with the screen QEMU dumps.
- `sink.py`: server side: `tools/bridgerecon/fakebridge.py` plus the WebSocket that records the video and sends the script.
- `judge.py`: checks the recording (picture count, keyframes, decoder complaints, PSNR).

`LIVE_BUILD=<dir>` reuses a build, `LIVE_KEEP=<dir>` keeps video and logs.
