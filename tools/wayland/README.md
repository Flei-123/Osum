# tools/wayland

Gates and test clients for `wayd`, the Wayland server (`kernel/user/wayd.fi`, `wl_*.fi`).

- `run.sh` -- build + protocol checks (gate `wayland`).
- `input.sh` -- acceptance run with real libwayland clients (`wlin.c`) on a booted system: keymap, focus, keys, pointer, text and
  image/png clipboard in both directions, DevTools keys (F12, Ctrl+Shift+letter, Ctrl+Tab), drag and drop between windows
  (`kernel/user/wl_dnd.fi`; `wlin` options `dragsrc`, `dragdst`, `dragtext=`), lock screen, layout switch (gate `waylandinput`, start through `/root/jarvis/bin/heavy`).
- `wlin.c` + `wlpng.h` -- the test client. `wlpng.h` holds the image/png probes (F1 native set, F2 native get, F3 copy through a
  Wayland source); it is a header because other gates compile `wlin.c` alone.
- `dragbar.sh` -- `input.sh` with `DRAGBAR_ONLY=1` + `input_dragbar.sh`: the drag icon over the task bar, wayd under uid 1000 and an app label (`ASUID_LABEL` of `asuid.c`).
- `asuid.c` -- launcher that drops to a user id; `input.sh` runs wayd as the session user, uid 1000 (as xfxd does on a device; `WAYD_UID=0` = root) while the clients stay root. `wlicon.h` -- the drag icon of `wlin` (`dragicon`, section 7d).
- `scale.sh` + `wlscale.c` -- HiDPI: the test client reads `wl_output.scale`, draws a tabbed header at that scale with `set_buffer_scale`; booted at `uiscale=2` and `uiscale=1` (control): output scale + enter, window = buffer 1:1, header height x scale, tab click in logical coordinates, maximize configure in logical size; `BASE_WAYD=<elf>` is the counter-proof with the old wayd (gate `wayscale`).
- `mixed.sh` + `wlmixed.c`, `mixedpix.py` -- a window put together like Firefox (toplevel at the integer scale, content subsurface at the fractional one,
  `wp_viewport`): the scale changes from 100 to 150 % while it runs, then it is maximized and every surface must be where it belongs, the content unblurred;
  `BASE_WAYD=<elf>` is the counter-proof with an older wayd (gate `waymixed`).
- `fit.sh` + `wlfit.c` -- a toplevel larger than the work area gets a window, also when the client keeps its buffer and only
  commits again (winewayland); `BASE_WAYD=<elf>` is the counter-proof with an older wayd (gate `wayfit`).
- `protocols.sh` + `wlprot.c`, `wlprot_primary.c`, `wlprot_input.c`, `wlprot.h` -- one real client per further global at `uiscale=2`: xdg-output, fractional scale,
  presentation time, primary selection (own and second client, wrong serial refused), xdg-activation (a minimised window
  returns only with a genuine token), text-input v3 (enter/leave) and idle-inhibit (kernel idle clock) (gate `wayproto`).
- `popup.sh` (+ `popup_stack.sh`, client `wlpop.c` + `wlpop_stack.h`), `damage.sh`, `foot.sh` -- popups and their stacking, damage tracking, the real `foot` terminal.
- `zerocopy.sh` + `wlzc.c` + `zcstat.py` + `zcmutant.sh` -- what one commit costs between wayd and the scan-out (copied pixels, composes, culled pixels per commit, frame callback pace, no callback while minimized); two counter-proof wayds (gate `wayzerocopy`, `docs/DISPLAY-PATH.md`).
- `fence.sh` + `wlfence.c` -- a dma-buf the GPU is still rendering: shown after its fence, other clients go on, a hung fence holds the window for 100 ms; two
  counter-proof wayds (gate `wayfence`; the driver is the fake one of `compat/linuxkpi/gembridge/qemu`).
- `gen.py` / `genkeys.py` -- generate `wlproto.fi` and `wl_keytab.fi`; the gates fail if the committed files differ.

Clipboard bridge code: `kernel/user/wl_data.fi` (text, selection state), `wl_image.fi` (image/png streaming), `wl_fd.fi` (poll/close).
