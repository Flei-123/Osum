# Encrypted root: install + boot prompt (K-019)

Install
- GUI: installer window, whole-disk tab and "Install beside": tick "Encrypt the disk", type the passphrase twice
  (8-100 printable ASCII characters), write down the shown recovery key and confirm it.
- CLI: `install /dev/hda --yes --crypt <passphrase>` (whole disk),
  `dualcli /dev/hda --yes --crypt <passphrase>` (beside). Both print the recovery key once.
- Layout on the root partition: 8 header sectors (OSUMCRYPT, Argon2id t=2 m=32MiB p=4) + XTS-AES-256 data.
  Tweak = sector number relative to the data start.
- Key slot 0 = passphrase, slot 1 = recovery key (40 random digits in groups of 5). It is shown at setup only.
- Header offset 0x50: keyboard layout of the boot prompt (the installer session's layout, 0 = US).
- The kernel uses the whole partition behind the header, so a moved (bigger) root can grow.

Boot prompt (kernel/crypto/cryptboot.fi)
- Appears when the root partition carries the OSUMCRYPT header. Five tries, `*` echo; then no mount.
- Test rig only: `kryptopw=<pass>` on the kernel command line skips the prompt.
- Keyboard: PS/2 (i8042), USB HID, Surface Aggregator (SAM, e.g. Surface Laptop 4) and I2C HID, with the
  stored layout. The recovery key is typed with or without the '-' (German layout: '-' is left of the right
  shift key). Only PS/2 and USB are proven by the gate; SAM and I2C HID are untested at this prompt.
- While the prompt waits, typed keys are kept out of the serial log and the hang watch stays quiet.
- Not covered: Bluetooth keyboards. On a Surface, keep a USB keyboard at hand for the first encrypted start.

Passphrase AND recovery key lost = data lost. Changing the passphrase later is not offered yet.

Gate: `tools/rootmove/run.sh`, `tools/cryptinst/run.sh`.
