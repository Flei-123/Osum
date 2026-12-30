# tools/sliderhold

Gate: a slider that was grabbed follows the pointer until the button is up, wherever the pointer goes.

`run.sh` runs the real Settings app and the quick settings panel on the Linux host (`tools/settingspreview/src`, scripted
pointer) and drags pointer speed and volume while the pointer drifts off the bar and out of the window. Counter-proofs:
one mutant of `fuiscene/fshold.fi` (page rebuild forgets the drag), one of `fuiapp/host/axtree/haxmove.fi`.

The part before the app (which window hears the pointer) is `tools/ptrcapture`.
