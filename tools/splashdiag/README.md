# splashdiag gate

Purpose: the kernel splash (`kernel/gfx/splashdiag.fi`, called from `bootsplash.tick`) stays silent for 20 s (word `bsydiag=<ms>` changes that), then draws six lines under the spinner: boot seconds and init stage/step; the running init step and guarded sub-step with name, age and limit (`init/stepwatch.fi`); the interrupted instruction (`at <rip> <symbol>`) and task kind; stick counters (`mscstall`); `fs=`/`spawns=`/`begun=`/`skips=`. With an explicit `bsydiag=<ms>` the same data is also echoed on serial (`splash: strip ...`) once per redraw. Machines without a keyboard in the loader (Surface) can then be diagnosed from a photo.

Entry point: `STICK_IMG=<img> OLD_STICK_IMG=<img without the strip> /root/jarvis/bin/heavy bash tools/splashdiag/run.sh`.

Registered in `tools/qa/gates.tsv`.
