# drmlib/hosttest

Host-side checks for the unmodified Linux DRM libraries that `tools/drm/drmlib.sh` builds on the shim: one `*test.c` per
library, the shared check interface in `drmtest.h`, and `slabstub.c` (the recycling `kmem_cache` the tests share).

What each test covers and which mutants it has to catch: `../README.md`. Gate: `drmlib`.
