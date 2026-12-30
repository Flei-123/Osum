# kernel/drv/hid

Input drivers: PS/2, USB HID report path, I2C-HID touchpads, and input configuration.

- `gestact.fi` executes the action a three/four finger gesture is mapped to (window switch, Super chords, media hotkeys, middle button); `hidin.fi` only resolves gesture id -> action id via `lib/touchgest/gestmap.fi` and the options of `tpcfg.fi`. A swipe with a continuous action (volume, `gestmap.step_action`) repeats it per distance step (`swipe_step`), one volume key press each.
- `tpcfg.fi` reads `/etc/touchpad.conf` (`natural=true` default) and owns the dedicated sub-pixel touchpad scroll accumulators (`1/16 px` units + `scroll_end_seq`), decoupled from `ps2m` / `mouse.natural`.
- `ptrcfg.fi` reads `/etc/mouse.conf` (pointer speed, "Enhance pointer precision" = Windows-style ballistics from `lib/ptraccel/winaccel.fi` per device class mouse/touchpad, see docs/INPUT.md 4b, `mouse.natural` for discrete mouse wheels, `pointersize` 1..4 for the pointer image size).
- `ps2m.fi` / `ps2m-aus.fi` PS/2 mouse driver and discrete wheel path (`wheel`, `hwheel`).
- `inputpump.fi` the one way input drivers are drained (desktop loop: everything; pointer task: `InputOps.poll_pointer`, nothing that reaches the window server).
- `inevq.fi` ordered queue of button changes and gesture actions for the desktop loop; `ptrstat.fi` pointer latency counters (`/proc/inputdiag`).
- `hidin.fi` HID report consumer: feeds `lib/touchgest/gest.fi`, translates touchpad scroll to sub-pixel `1/16 px` deltas (`gfx.mouse_scroll` / `gfx.mouse_scroll_end`), keeps raw-pad fallback when gestures are off.
- `hidraw.fi` raw report descriptor and input reports of generic USB HID devices behind `/dev/hidraw*` (system calls: `sys/sysinput.fi`, `sys/syshidraw.fi`). Gate: `tools/devmodel`.
- `i2chid.fi`, `i2camd.fi`, `amdgpio.fi` I2C-HID host, AMD DesignWare ACPI walk, and pinctrl-amd attention sampling.
- `i2chid/i2chid_scan.fi` walks the namespace for PNP0C50 nodes; when none is present on an AMD CPU it reads the absent nodes too (`aml_force_absent`, shown as `forced=1`) and runs each node's `_PS0` first (`dps0=`). `amldiag.fi` keeps the per-node diagnostics for `/proc/inputdevs`.
- Gates: `tools/hid`, `tools/hidwheel`, `tools/ptrcfg`, `tools/sam`, `tools/i2csim`, `tools/i2camd`, `tools/touchsim`. Real-hardware dump: `docs/hwsnap.md`. HP touch screen (WCOM481A, `_DSM` descriptor register 0) is covered by `tools/touchhp` against the real HP DSDT.

`hidtdiag.fi`: per-device touch counters (touch vs pen reports, complete vs partial frames, max contacts, gesture events, Device Mode write) shown as `touch dev=N ...` lines in `/proc/inputdiag` (`kernel/fs/procinput.fi`) and as `touchdiag:` serial lines in the touchhp gate. `hidmode.fi` writes Device Mode 2 to touch screens and 3 (PTP) to touchpads.

- Key lines in the serial log: only `keylog.fi`, and only after the boot word `keylog`; `--product` kernels are built with the empty `keylog-off.fi`. Gate: `keylog`.
- Key repeat: `kbdrepeat.fi` holds the repeat state (delay 300 ms, 30/s, `set` to change; drops PS/2 hardware autorepeat makes), `kbdrepeatrun.fi` injects due repeats (polled from `ui/wm/wmkeys.fi`). `kbd.fi` is the one `on_code` funnel for scan code set 1. Gate: `termr3-keys` (`tools/termr3/keys.sh`).
- PS/2 media keys (`kbdmedia.fi`): volume, mute and play/pause, next, previous are latched as shell hotkeys; the transport keys reach the player through the media session (`taskbar/tbmedia.fi`). Gates: `fnkeys`, `vplayui`.
- Fn media keys (`hidmedia.fi`): HID consumer usages arrive as edges; `apply` sends make on press and break on release and arms `kbdrepeat`, so holding volume/brightness repeats (mute never repeats). Gate: `fnkeys` (section 1c, `hksim.fi` sim).
