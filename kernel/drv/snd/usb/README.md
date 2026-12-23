# snd/usb

USB Audio Class 1 playback backend of the audio hub (software-driven ring over xHCI isochronous OUT).

- Files: uastate.fi (state layout, constants), uapump.fi (ring to isoc TD packetizer, run from the hub tick and position reads), uactl.fi (SET_INTERFACE, sampling rate, mute, volume), uaaudio.fi (AudioOps, attach/detach).
- Callers: kernel/usb/usb/usbaudio.fi (bind: parses the config with lib/uac, attaches, switches the hub), kernel/drv/snd/audroute.fi (default device policy), kernel/drv/snd/audio.fi (backend B_USB).
- Controller ownership: uastate S_CTL holds the usbwin window of the device; uaaudio/uapump select it around every controller call.
- Format: 16 bit stereo at 48000 (fallback 44100); the hub volume is replaced by the feature unit when the device has one.
- Gates: usbaudio (QEMU, wav compare), uac (host protocol half), xhciisoq (isoc test bed, word isoctest).
