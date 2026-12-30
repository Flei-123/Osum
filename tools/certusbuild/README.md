# tools/certusbuild

Gate: the Certus browser builds, a broken build stops the stick build, and the booted stick shows a page in it.

- `run.sh` run through `/root/jarvis/bin/heavy` (needs KVM). Also goes red once the pinned Firn no longer needs
  `kernel/user/certus/qualifyaliases.py`.
- Sources of the browser: `tools/certus/source.sh`. Images without a browser: `CERTUS_BUILD=0` (test images only).
