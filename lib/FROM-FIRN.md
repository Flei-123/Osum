# Library parts that came from Firn and now live here

Since the Firn pin moved to `c8bf10fe` (round FUI-ALL, 30.09.2026), the
public Firn repository no longer carries these modules. OrientOS still
needs them (`kernel/app/knetz.fi`, `fetch.fi`, `jarvisd.fi`, `fcrelay.fi`,
`ksiegel.fi`), so they are kept in this tree, exactly as they were in the
old pin `7b4c22b1` **with Osum patch 0003 already applied** (the callers
look at the answer of `buf_reserve`):

| path here | was in Firn |
|---|---|
| `lib/tls/` (der, keys, tls, x509 + the two `_main` checks) | `lib/tls/` |
| `lib/std/crypto/{big,chacha,crypto_main,ecdsa,gcm,hkdf,rsa,sha512,x25519}.fi` | `lib/std/crypto/` |
| `lib/std/crypto/sha256.fi` (scalar only, no `accel` import: firnc1 cannot compile the vector intrinsics) | `lib/std/crypto/sha256.fi` |
| `lib/media/video/h264enc/` (H.264 screen encoder, exact copy of Firn 0.1.6070) | not in the pinned Firn yet |

`$FIRNLIB` points at this `lib/`, so `import tls.tls` and
`import std.crypto.chacha` resolve here first; everything else under
`std.*` still comes from the pinned Firn toolchain (`firn.toolchain`).

`lib/media/video/h264enc/` is only here until the pin reaches 0.1.6070: that Firn rejects unmarked raw pointers in a
program's own files, which the kernel sources still have. `tools/firnpin/check.sh` then reports the copy as a duplicate;
delete it. Fixes go to Firn first.

Licence: MPL-2.0 (Firn), author Justin — unchanged, see the SPDX lines.
Its change (former patch 0003) is contained in these copies.

Shadow list and check: `tools/firnpin/shadows.txt`, `bash tools/firnpin/check.sh`.
