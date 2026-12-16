# tools/qa/hw_walk

Hardware walk against a real device over the bridge (`/root/jarvis/data/surface-device.owner` is the device lock).

- `bridge.py`: HTTP client for the bridge server (`Bridge(device=..).run/.job/.read/.online`); replies above 2 KB stall for 150 s.
- `main.py`, `run.sh`, `registry.py`, `context.py`, `report.py`, `kv.py`, `checks/`: the walk itself and its checks (`selftest.py` runs them against a recorded device).
- `gpu_trial.py`: boot-trial helper for the Surface GPU words (apply the dev feed, add/remove boot words on the default ESP entry, read the `/proc/intelgpu` fields, reboot, `wait` for the device to answer again after a reboot); `selftest` checks the cfg editor and the whole ESP edit flow offline against `fake_bridge.py` (in-memory device that refuses unknown commands). Recipe: `docs/INTEL-GPU.md` section 19.2/19.3.
- `gpu_trial.py run`: the whole Surface GPU trial in one call (feed, stage after stage with boot words, reboot, readings and measurements, rollback on any failure, metrics); split into `trial_esp.py` (ESP cmdline), `trial_device.py` (apply, reboot, wait), `gpu_stages.py` (stage table = the field contract with the kernel), `trial_measure.py` (readings, every reply below 2 KB), `trial_metrics.py`, `trial_run.py` (lock, orchestration, rollback). `selftest` runs everything offline against `fake_surface.py` (in-memory Surface on top of `fake_bridge.py`). Design and stage list: `docs/INTEL-GPU.md` section 19.9.
