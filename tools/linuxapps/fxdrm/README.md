# tools/linuxapps/fxdrm

Copy-protected media (Widevine) in the musl Firefox pack. We never distribute Google's module: Firefox downloads it
itself after the user allows DRM, and the file stays unmodified.

- `install.sh` -- called by `../prep-firefox.sh`; needs the `gcompat` package in the root. Adds the loader name
  for the shim and removes Alpine's prefs that hide Widevine.
- `check.sh <workdir>` -- gate: the current module resolves in the app root (with a counter-proof)
  and Firefox does not hide it. Needs network.
- End to end in QEMU: `../probes/widevine.html`.
