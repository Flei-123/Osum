# tools/linuxapps/fxdrm

Copy-protected media (Widevine) in the musl Firefox pack. We never distribute Google's module: Firefox downloads it
itself after the user allows DRM, and the file stays unmodified.

- `install.sh` -- called by `../prep-firefox.sh`; needs the `gcompat` package in the root. Adds the loader name
  for the shim and removes Alpine's prefs that hide Widevine.
- `check.sh <workdir>` -- gate: the current module resolves in the app root (with a counter-proof)
  and Firefox does not hide it. Needs network.
- End to end in QEMU: `../probes/widevine.html`.

## The GMP sandbox stays off (open)
With `MOZ_DISABLE_GMP_SANDBOX` removed the module process dies (`MOZ_CRASH "Cannot load plugin as library"`):
the sandbox is closed before the module is loaded, so musl may no longer open the shim `ld-linux-x86-64.so.2`
(`MOZ_SANDBOX_LOGGING=1` shows `attempt to open unexpected file`). This is not a kernel gap. Linking the shim
into the `firefox` binary (`patchelf --add-needed`) is no way out: Firefox then opens no window.
