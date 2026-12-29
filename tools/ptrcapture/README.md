# tools/ptrcapture

Gate: the window that saw a button go down keeps the pointer until the last button is up (`kernel/ui/wm/wmcapture.fi`).

`run.sh` boots a kernel with the word `hwheeltest`; `kernel/ui/wm/wmcapturedemo.fi` presses in one of two windows, moves
over the other and beside both, releases there and prints what each window heard (`pc:` lines). Counter-proof: the same
rows on a mutant that always answers with the window under the pointer.

The way from the window to a slider in an app is measured without QEMU by `tools/sliderhold`.
