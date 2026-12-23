# tools/certuscursor

Gate `certuscursor`: the real Certus shows the right mouse pointer (I-beam over the address bar and text fields,
hand over links and toolbar buttons, wait / not-allowed / resize / crosshair / grab / help from CSS `cursor`).

- `run.sh` builds Certus (`tools/lib/extprog.sh certus`), serves `page.htm`, opens it through the handler registry,
  moves the pointer with `drive.txt` and judges the `wm: form=` serial lines with `check.py`; counter-proof `noshapes`.
- The path under test: Certus `r_cursor` (Certus tree, `lib/window/osum.fi`) -> `kernel/user/uikit/uishape.fi` -> `WIG_CURSOR`
  -> `kernel/ui/wm/wmcursor.fi`.
- Related: `tools/cursor` (shapes of the kernel's own windows), `tools/browserdef` (opens Certus through the handler registry).
