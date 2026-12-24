# kernel/user/secretd

The parts of `/bin/secretd` (`kernel/user/secretd.fi` holds the start checks, the main loop and the interface registry):
`org.freedesktop.secrets` for Linux apps, stored by vaultd. Trust chain and wire format: `docs/vault/vaultd.md`.

| module | job |
|---|---|
| `callers.fi` | bus sender -> pid (told by the bus) -> kernel label; the only source of identity |
| `vault.fi`, `item.fi`, `attributes.fi` | the app-secret requests of vaultd and their encoding |
| `service.fi`, `collection.fi`, `itemobject.fi`, `prompts.fi`, `properties.fi` | one D-Bus interface each |
| `search.fi` | searching, with the unlock question when the vault is locked |
| `names.fi`, `replies.fi` | object paths, shared answers and errors |

Started by `kernel/user/xdgsession.fi`. Gate: `tools/secretservice/qemu.sh`.
Not served: encrypted sessions (`dh-ietf1024-...`), further collections, change signals (they would tell other apps).
