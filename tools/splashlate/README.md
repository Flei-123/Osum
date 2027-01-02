# splashlate

Gate `splashlate` (`run.sh`): compiles `kernel/gfx/bootsplash.fi` on the host against `stubs/` and drives it from
`oracle.fi`: the desktop takes the screen while a spinner frame is still being painted, which must trigger a repaint.
