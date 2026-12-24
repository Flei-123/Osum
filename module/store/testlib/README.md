# module/store/testlib

What test drivers share: `takeover.fi` claims the boot display and then moves the scanout of QEMU's standard VGA away
(`disp{fail,hang,freeze}.fi`, gate `tools/bindrescue/run.sh`); `wedge.fi` stops the CPU with interrupts off like a wedged
bus (`dispfreeze.fi`, and `hangdemo.fi` of `tools/drvstore/guard.part.sh`). Built with
`tools/module/build.sh --libdir module/store/testlib`.
