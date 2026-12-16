# tools/qa/hw_walk

Hardware walk against a real device over the bridge (`/root/jarvis/data/surface-device.owner` is the device lock).

- `bridge.py`: HTTP client for the bridge server (`Bridge(device=..).run/.job/.read/.online`); replies above 2 KB stall for 150 s.
- `main.py`, `run.sh`, `registry.py`, `context.py`, `report.py`, `kv.py`, `checks/`: the walk itself and its checks (`selftest.py` runs them against a recorded device).
- `gpu_trial.py`: boot-trial helper for the Surface GPU words (apply the dev feed, add/remove boot words on the default ESP entry, read the `/proc/intelgpu` fields, reboot, `wait` for the device to answer again after a reboot); `selftest` checks the cfg editor and the whole ESP edit flow offline against `fake_bridge.py` (in-memory device that refuses unknown commands). Recipe: `docs/INTEL-GPU.md` section 19.2/19.3.
