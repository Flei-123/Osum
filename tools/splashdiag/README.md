# splashdiag gate

Purpose: the kernel splash (`kernel/gfx/splashdiag.fi`, called from `bootsplash.tick`) stays silent for 20 s (word `bsydiag=<ms>` changes that), then draws three lines under the spinner: boot seconds and init stage/step, stick counters (`mscstall`), `fs=`/`spawns=`. Machines without a keyboard in the loader (Surface) can then be diagnosed from a photo.

Entry point: `STICK_IMG=<img> OLD_STICK_IMG=<img without the strip> /root/jarvis/bin/heavy bash tools/splashdiag/run.sh`.

Registered in `tools/qa/gates.tsv`.
