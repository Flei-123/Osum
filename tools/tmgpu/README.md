# tools/tmgpu

Host gate `tmgpu` for the task manager GPU page: `model.fi` is an oracle for `kernel/user/tmgpumodel.fi` (which memory may show a used/total bar, kind derivation for older kernels, frame-rate window) and for the RC6 busy math `lib/gpu/intel/rc6util.fi`. `run.sh` also runs three mutants of the model that must turn the oracle red.

Screen-level check (QEMU, framebuffer case) lives in `tools/taskmgr2/run.sh` + `gpucheck.py`; the Intel case is covered by the model oracle and a fake Intel report text (QEMU has no Intel GPU).

Window math (`display_busy_pm`, `frame_time_x10`, `engine_busy_pm`, `load_pm`, `shared_limit_bytes`, `shared_shown`) is pinned by the same oracle; their mutants must also turn it red. `kernel/user/tmgpuwin.fi` holds the per-window state, `kernel/fs/procfs/pfgpu.fi` writes the counters it reads.
