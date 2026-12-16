# tools/usbaudio

Gate `usbaudio`: USB audio playback in QEMU (qemu-xhci + usb-audio, wav capture).

- `run.sh` builds the kernel, plays the audsine tone and compares the wav (`wav_tone.py`: frequency, level, gaps), plus unplug during the stream, rate refusal, no-device and `noaudio` controls and two lib/uac mutants.
- Code: kernel/drv/snd/usb, kernel/usb/usb/usbaudio.fi, lib/uac.
