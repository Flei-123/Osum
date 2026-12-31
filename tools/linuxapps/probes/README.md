# tools/linuxapps/probes

Pages for manual Firefox probes in QEMU: `FX_PAGE=probes/<page>.html ../fxpage.sh <workdir> <outdir>`.

- `everyday.html` -- CJK text, EME key systems (ClearKey, Widevine), screen sharing on a key press, then Teams.
- `widevine.html` (+ `widevine.prefs`) -- waits for Firefox to fetch Google's Widevine module, then plays the public
  Shaka demo asset and reports the playback position. Needs network.

For the Widevine probe pass `FX_CDM=<dir>` filled by `probes/fetch-widevine.sh <dir>`: the run then does not depend on
Firefox downloading the module.
