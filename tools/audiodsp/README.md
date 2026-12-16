# tools/audiodsp

Host measurement of `lib/audiodsp` (gate `audiodsp`, `bash tools/audiodsp/run.sh`, seconds).

- `resamp_cli.fi` / `measure.py`: resamples test tones with the real converter code and measures THD+N, aliasing and passband flatness (Blackman-Harris analysis); the old kernel path is modelled bit-exactly as the contrast.
- `quant_cli.fi` / `measure_quant.py`: float -> 16-bit harmonic distortion at -60 / -75 dBFS against the old truncation.
- `gen_resamp_table.py`: regenerates `lib/audiodsp/resamptab.fi` (keep HALF_TAPS / PHASES equal to `resamp.fi`).
- `run.sh` also runs mutation controls (every mutation must turn the measurement red) and checks the mixer wiring.
