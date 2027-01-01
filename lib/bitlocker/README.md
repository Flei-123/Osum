# lib/bitlocker

Read-only support for BitLocker volumes (Windows 7 and newer). No I/O and no allocation: callers hand in sectors and buffers.
Format sources: the documentation of libbde, dislocker and cryptsetup BITLK (no code taken over).

- `volume.fi`: recognises the volume header and the metadata block, describes the volume (`Volume`).
- `entries.fi`: walks the metadata entries.
- `unlock.fi`: key protectors (clear key, recovery password, user password) to the volume key (FVEK). Runs in ring 3.
- `layout.fi`: which unit of the plaintext view comes from where (relocated header, hidden metadata, not yet encrypted).
- `cipher.fi`: decrypts data units, AES-XTS 128/256 and AES-CBC 128/256. The Elephant diffuser (Vista style) is refused.

Used by `kernel/fs/volio.fi` (decrypting block layer) and `kernel/user/winvol` (unlock). Gate: `tools/windrive`.
