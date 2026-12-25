# tools/mscstall

Gate for the stick-read hardening: a stick that is slow or silent must never leave the boot in a silent spinner.

- `run.sh`: `[STICK_IMG=<new>] [OLD_STICK_IMG=<before>] bash tools/mscstall/run.sh`; without STICK_IMG it builds the stick itself (run through `heavy`). Boots the stick on q35 + qemu-xhci + usb-storage behind a QEMU throttle and changes the throttle at run time once the kernel reports `usb: msc blocks=`.
  - healthy stick: no step-down, no stall;
  - big reads too slow: `mscrun: run limit sectors=16` (run length 64 -> 16 -> 1 sector);
  - stick stops answering: `mscrun: stick stalled, failing fast`, then the RAM copy and the notice screen; after the mount the boot goes on once the stick answers again (the hang detector only reports here: QEMU freezes the guest CPU while it cancels a request; `slowdisk.c` keeps that short);
  - every cache flush takes 3 s (`slowdisk.c`, preloaded into QEMU): the driver waits, nothing stalls or hangs;
  - boot word `nomscrun`: one BOT command per sector (read commands at the login screen);
  - counter-proof: the stick before the hardening never prints these lines, never reaches the RAM copy and gets reset by the hang detector.
- Code under test: `usbbind.bot_within` (time limit per command), `kernel/usb/usb/mscrun.fi` (ladder), `kernel/usb/usb/mscstall.fi` (stall tracking), `kernel/block/rootnote.fi` (`stall_notice`), `kernel/block/rootdiag.fi` (stick counters line), `usbbind.bot` (last failed step).
- QEMU only: real sticks and the Intel xHC are untested; the throttle models latency, not a stalled endpoint.
