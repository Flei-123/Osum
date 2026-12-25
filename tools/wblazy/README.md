# tools/wblazy

Gate for lazy write-back: an overwrite survives `kill -9` after `sync`, shutdown
and the idle flush, reads see the new data, and the device command counts stay
low. A disk with nothing left to write gets no more cache flushes. `wbw.fi` is the writer that runs in the guest.

Run: `bash tools/wblazy/run.sh` (`KERNEL=<mb>` reuses a built kernel,
`KEEP=<dir>` keeps the images).
