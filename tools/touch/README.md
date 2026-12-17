# tools/touch

Gate `touchptr` (`run.sh`): QEMU with the window server's GUI stage held (`wmhold`, fonts disk). Boot word `touchinj`
replays fixed finger scripts (`kernel/drv/hid/hidtouchsim.fi`) into `hidin.touch_raw`; the QEMU monitor then moves the mouse.

- Pointer: hidden by touch (first fingers, again by the later scripts), shown by the mouse move. Counter-proofs: without `touchinj` never hidden; without mouse moves never shown again.
- E_TOUCH: finger 0 on an opted-in window -> `wm: touch down/up`; finger 1 on the desktop stays mouse emulation; a finger the tracker flags as palm -> `wm: touch cancel` (never an up).
- Pan: a one-finger flick inside a window that did not opt in scrolls in pixel steps on the touchpad scroll channel (`scroll=` counter of `touch_say`, differences between the `touchsim: pan start/lift/end` lines), keeps scrolling after the lift (inertia) and is no mouse drag. Counter-proof: a kernel built from a lib copy without the pan rule drags the mouse instead (`KERNEL_FIRNLIB`).
- Callers: `kernel/ui/kgui/kgstage.fi` (hold loop), `kernel/drv/hid/hidin.fi` (`touch_contacts`), `kernel/ui/wm/wmtouch.fi`, `kernel/ui/wm/wmcursor.fi`.
- Host-side logic of the gestures: `tools/touchgest/run.sh` (oracles + mutants, incl. `oracle_pan.fi`).
