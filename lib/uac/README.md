# lib/uac

USB Audio Class 1 protocol half: configuration descriptor parsing (streaming interfaces, PCM format type I, sampling rates, isochronous OUT endpoints), alt-setting selection, packet frame accounting, sampling-frequency and volume control values. No USB traffic.

- Gate: `tools/uac/run.sh` (host oracle plus mutation controls).
- Not used by the kernel yet: the audio-hub USB backend is open (roadmap r1253).
