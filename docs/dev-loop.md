# Dev loop rules for workers

Goal: a change is checked in minutes, not hours. The server is not the bottleneck (64 cores, KVM, ~18 of 20 heavy slots usually free); idle waiting and serial runs are.

## Rules

0. The loop for one program: edit -> `bash tools/qa/gates.sh --changed --run` (checked) -> `bash tools/devpush/push.sh <program> --device <id>` (on the device, app restarted). No feed, no reboot. Kernel changes still go through `tools/ota/publish-dev.sh` + `ota apply` + reboot.
1. Iterate with the quick tier of the changed area only: `bash tools/qa/gates.sh --changed --run` (default level quick, 8 gates in parallel). Run a single gate directly while you are fixing it.
2. Start independent heavy work in parallel: several `/root/jarvis/bin/heavy ...` calls at once, never one after the other. Gates of one `gates.sh` run already overlap (`--jobs`, default 8).
3. Do not poll once a minute. Start the run with `setsid nohup`, then wait on the process (`wait`, or one `sleep 60`-`sleep 120` between checks, and only read the tail of the log).
4. Run the full set only once before the merge: `bash tools/qa/gates.sh --changed --merge --run`.
5. A red gate gets its counter run on old main automatically and in parallel (`--counter red`, default): red there too = PREEXISTING, green there = your change. Do not start a second manual counter run afterwards.
6. Builds: never disable the build cache (`OSUM_BUILD_CACHE=off` only for cache tests). The cache key follows source content only; commit hash and image id are stamped after the compile, so a new commit without kernel source changes is a hit (about 3 s instead of 25-58 s).
7. A gate that boots several VMs starts them side by side (see `tools/sam/run.sh`).
8. Clean up: `mktemp -d` + `trap`, remove your worktree and branch after the merge.
9. Write driving scripts that survive a new look and a full server: click by name, wait for the event (`tools/design/README.md`). `gates.sh --run` refuses a branch that adds clicks on fixed positions or waits of 3 s and more without a reason.
10. Take the shared parts of `tools/lib` (program build, machine end, summary) instead of a copy of them.

## What the quick tier runs for a code change

- `smoke`: one boot; desktop, Settings and terminal open, no panic or user fault. `smoke-guiapps-mousepad` and `smoke-qa-check` stay mandatory.
- `smoke-desktop`, `smoke-k15`, `smoke-ps2`, `update`, `settingsman`, `wd` are level `full`: run them with `--merge` before the merge.
- A change inside one app pulls no kernel, driver or WLAN gate (`tools/qa/appscope.py`, gate `qaselect`).
- A gate that is already red on main is left out and named: its verdict would be ignored anyway (`--known-red` runs it). Nightly re-checks those gates over the week, so a repaired one comes back by itself (gate `qacounter`).

## Commands

| Need | Command |
|---|---|
| gates for my diff, quick | `bash tools/qa/gates.sh --changed --run > log 2>&1` |
| explicit gates | `bash tools/qa/gates.sh --changed --only a,b --run` |
| one program onto a device | `bash tools/devpush/push.sh <program> --device <id>` (`--rollback` undoes it; developer mode only) |
| before the merge | `bash tools/qa/gates.sh --changed --merge --run` |
| no counter run | `--counter off` (`all` = start the old-main run together with every gate) |
| gate wall times | `bash tools/qa/gates.sh --times` |
| build cache proof | `/root/jarvis/bin/heavy bash tools/kernel/buildcache-test.sh` |

## Build cache facts

- User programs too: `$FIRNC -c kernel/user/<program>.fi` returns the stored object when the sources it read are the same (about 0.2 s instead of 10 s). It works across worker dirs, needs nothing in the gate except `tools/lib/firnenv.sh`, and prints the compiler's messages again on a hit.
- `tools/kernel/buildcache.sh`: whole-kernel key (sources, `lib/`, compiler); default dir `/root/.osum-bcache`, limit `OSUM_BUILD_CACHE_MAX_MB` (default 8192), least recently used entries are pruned first (a hit refreshes the entry).
- `tools/build-kernel.sh` compiles with the placeholders `HASHSTMP` / `IMAGEID.PLACEHOLDER.STAMP` and `tools/kernel/stampobj.py` swaps in the real hash and image id (same byte size) in `k.o` and `uprog.o`. `OSUM_BUILD_HASH=<8 chars>` overrides the git hash (used by the cross-commit test).
- A kernel source change in any file misses the whole kernel once (one compile unit), then hits for every later build of the same sources.
