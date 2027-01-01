# tools/windrive

Internal Windows drives (NTFS, BitLocker), read only. Code under test: `lib/bitlocker`, `lib/winvol`,
`kernel/fs/ntfs`, `kernel/fs/volio.fi`, `kernel/block/roguard.fi`, `kernel/user/winvol*`, the Explorer.

| Gate | What it proves |
|---|---|
| `run.sh` | BitLocker against images made by Windows; in the guest NTFS contents, permissions, unlock, no writes (disk checksum, with a negative control); prints timings |
| `fuzz.sh` | damaged NTFS/BitLocker structures (`damage.py`) never take the kernel down |
| `ui.sh` | the Explorer lists the unmounted drives, mounts on click, keeps them read only |

Fixture: `mkdisk.sh` (`mkvol.c` fills NTFS, `mkbitlk.py` re-encrypts it into a BitLocker volume, `images.sh`
fetches the test images by checksum). `guest.sh` builds and boots the guest; `bitlk_oracle.fi` runs
`lib/bitlocker` on the host.
