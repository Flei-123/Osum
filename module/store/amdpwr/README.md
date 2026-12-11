# module/store/amdpwr — write modules of the iGPU power experiments

Purpose: `main.fi` is the common body (boot guard, attach, state lines before/after); `act_<action>.fi` holds the
messages of ONE action. `tools/amdprobe/build.sh` copies `main.fi` + one action file (as `act.fi`) into a temp directory
per row of `tools/amdprobe/actions.tsv`, so package `amdpwr-<action>` contains exactly one action.
These modules are loaded only by an explicit `drvctl load` (see `tools/amdprobe/README.md`).

| action | messages | undo |
|---|---|---|
| gfxlow | GetMinGfxclk, SetHardMinGfxClk(min), SetSoftMaxGfxClk(min) | gfxauto |
| gfxauto | GetMin/MaxGfxclk, SetHardMinGfxClk(min), SetSoftMaxGfxClk(max) | - |
| vcnjpeg | PowerDownVcn, PowerDownJpeg | vcnup |
| vcnup | PowerUpVcn, PowerUpJpeg | vcnjpeg |
| gfxoff | AllowGfxOff (experimental) | gfxon |
| gfxon | DisallowGfxOff + wait for SMUIO status 2 | - |

A new action = one `act_<name>.fi` exporting `run()` and `announce()`, one row in `actions.tsv`, one scenario in
`tools/amdprobe/hosttest/scenarios.py`. A new message also needs an entry in `amdlib/smucmd.fi` `is_command` and its
Linux source line in the comment. Tests: gate `amdprobe`.
