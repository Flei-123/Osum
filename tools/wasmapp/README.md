# wasmapp: the one check of every WASM app

`bash tools/wasmapp/check.sh [app-dir...]` (default: all of `pakete/wasm/`), host only, about a minute per app.
Gate `wasmapps` in `tools/qa/gates.tsv`. Firn is the pinned one (`tools/lib/firnweb.sh`),
`WASMAPP_OUT=<dir>` keeps the packages and screenshots.

| File | Job |
|---|---|
| `check.sh` | runs the steps below for every app |
| `manifest_check.fi`, `sdk_keys.py` | the parser of `/bin/wasmhost` built for the host: accepts the SDK keys and each packaged `INFO` |
| `meta.py` | folder quality: rights, icon, store texts, both catalogs |
| `screens.py` | Node host: theme x scale x language, persistence, PNGs and `sheet.png` |

## The app's `screens` file

```
size=360x460
input=click:100,37;text:Laps;key:Enter
```

`size` is the window in design points; `input` is the host's input script (`click:x,y`, `text:abc`, `key:Name`,
`frame`), the same one `/bin/wasmhost --input` takes. It should leave the app filled with data it saved. Use keys
rather than clicks on buttons: button positions move with the language.
