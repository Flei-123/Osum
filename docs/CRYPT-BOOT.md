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
- Keyboard: PS/2 (i8042, the built-in keyboard of most laptops) and USB HID keyboards, with the stored layout.
  The recovery key is typed with or without the '-' (on a German layout '-' is left of the right shift key).
- Not covered: a keyboard behind a transport the kernel only brings up after the root mount (I2C HID,
  Bluetooth) was not tested; QEMU is the only test bed so far.

Passphrase AND recovery key lost = data lost. Changing the passphrase later is not offered yet.

Gate: `tools/rootmove/run.sh`, `tools/cryptinst/run.sh`.
