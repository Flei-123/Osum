# lib/uac

USB Audio Class 1 protocol half: configuration descriptor parsing (streaming interfaces, PCM format type I, sampling rates, isochronous OUT endpoints), alt-setting selection, packet frame accounting, sampling-frequency and volume control values. No USB traffic.

- Gate: `tools/uac/run.sh` (host oracle plus mutation controls).
- Used by kernel/drv/snd/usb and kernel/usb/usb/usbaudio.fi (audio-hub USB backend); also parses the feature unit (mute/volume).
