# pakete/wasm: the own WASM apps of the Store

One folder per app. Each is a Firn/fUi program that becomes ONE `.wasm`, the same file in a browser page and on
OrientOS (`/bin/wasmhost`, shipped in the image and OTA feed). `tally/` is the example to copy.

## A new app

1. `python3 tools/sdk/osdk.py new com.fleitec.<short> --kind wasm --dir pakete/wasm/<short>`
2. Write it like `tally/`:
   - `INFO` (manifest v2; `perm=` only what the app uses), `symbol.svg` (own icon), `store.info` (texts DE+EN)
   - `src/main.fi` window and input, further `src/*.fi` logic without UI, `src/*_test.fi` its tests
   - `src/locale/{de,en}.opmsg`, used through `appkit.texts`
   - `screens`: window size and the input script that fills the app (`tools/wasmapp/README.md`)
3. `WASMAPP_OUT=$(mktemp -d) bash tools/wasmapp/check.sh pakete/wasm/<short>`, then LOOK at
   `$WASMAPP_OUT/<short>/screens/sheet.png`. Green checks do not say the app looks right.
4. Browser preview: `FIRN_REPO=$(bash tools/lib/firnweb.sh) python3 tools/sdk/osdk.py run pakete/wasm/<short> --web`

Compiler, lib and Node host come from the Firn pin in `firn.toolchain` (`tools/lib/firnweb.sh`).

## Quality list

| Demand | Checked by |
|---|---|
| fUi widgets and the design tokens, no own colours or drawn buttons | review |
| light + dark, 100 / 150 / 200 % | check.sh (12 screenshots) + your eyes |
| DE + EN, the same keys in both catalogs | check.sh |
| mouse and keyboard: every action reachable by both | `screens` script + review |
| touch: targets at least 40 pt high (`vlist_set_row_pt`), nothing needs hover or right click | review, try in a phone browser |
| saves through `services.svcstore`, state is there after a restart | check.sh |
| minimal rights in `INFO` | check.sh (only rights wasmhost knows) + review |
| own icon, store texts, one screenshot | check.sh + review |
| logic has tests | check.sh |

## Publishing

Publish an app live only once the OTA feed carries `/bin/wasmhost` (kernel app ABI 2); before that a device cannot
start it (packages say `abi=2`, so older systems refuse them). `tools/store/opk-feed-live.sh <out>/feed/<app>.opk`
puts the package into the signed device feed. The catalog entry (`apps.tsv`) with the texts of `store.info` has no
helper yet.

## Fill a gap where it belongs

Missing in fUi or the SDK: add it there (Firn `lib/`), never work around it in the app. What `/bin/wasmhost`
cannot do yet (audio, touch scrolling, roadmap r1814) belongs in the roadmap, not in an app.
