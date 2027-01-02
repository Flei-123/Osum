# tools/appdesktop

Pictures of Linux apps on the **full desktop** (login screen, taskbar, theme) instead of the bare window server that
`tools/linuxapps/run.sh` boots. Use this for every app screenshot shown to a person.

    W=/root/abbilder/appdesktop
    /root/jarvis/bin/heavy bash tools/appdesktop/build.sh $W <firefox-wd>/fxrun/spec.txt <vscodium-wd>/spec.txt
    /root/jarvis/bin/heavy bash tools/appdesktop/boot.sh $W/img/osum-usb.img tools/appdesktop/apps/vscodium.sh $W/vscodium

- `build.sh` + `spec.py` put the app trees of prepared roots into an `ODB=1` image (`tools/usbimg/build.sh`).
- `run.sh` boots it, logs in over ODB, runs a guest script from `apps/` and saves `login.png`, `desktop.png`, `app.png`.
  An optional steps script drives the pointer through the QEMU monitor (`tools/linuxapps/csdpointer.sh`).

A manual tool, no gate. The decoration rule itself is gated by `tools/winframe`.
