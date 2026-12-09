# kernel/drv/gpu/ramback

Test back buffer for QEMU (boot word `ramback`): stands in for the Intel GPU back buffer (`drv/gpu/intel/igback.fi`).
The WM draws into a RAM page; `fb.flip` -> `hook` copies it to the screen and counts (`ramback: presented=N` on serial).
A boot where setup works but nothing ever reaches `fb.flip` shows a blank screen and no counter line.

- Caller: `kernel/ui/kgui/kgstage.fi` (`surface`, after `igback.attach`).
- Gate: `tools/ramback/run.sh` (login screen and desktop, counter-proof against the old WM present path).
