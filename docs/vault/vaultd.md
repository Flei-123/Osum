# vaultd — one vault for passwords and passkeys

Status: **design only** (31.10.2026, roadmap P1-1 / r2414). Nothing in this file is built. Every statement marked "measured" was read from the tree on that date; everything else is a decision or an open question.

Decisions already taken by the Boss: passkeys live in OUR vault (Certus vault, Argon2id, fully local, no account needed); E2E sync is a concept only (`docs/PASSWORT-SYNC.md`); the product name of the feature is NOT "Hello" (proposal "Xoffi Key", Boss decides, name only in brand config).

Companion documents: `docs/vault/authenticator.md` (CTAP2/WebAuthn), `docs/PASSWORT-SYNC.md` (sync concept), `docs/PIN.md` (login PIN), `docs/ACTION-BUS.md` (caller identity), Certus `docs/TRESOR-FORMAT.md` (format v1).

---

## 1. What exists today (measured)

| Item | Where | Facts | Reusable? |
|---|---|---|---|
| Certus vault container v1 | Certus `origin/main`: `lib/vault/vault.fi` (637 lines), `vault_main.fi` (274), `argon2.fi` (477), `aes256.fi` (237) | Magic `CERTUSTRESOR`, header 84 octets, tag 32. KDF byte 1 = PBKDF2-HMAC-SHA256 (200 000 rounds), 2 = Argon2id (64 MiB, 3 passes, 1 lane; limits 1 GiB / 16 passes / 64 lanes read from file). Keys `EK/AK/CHK` = HMAC(MK, "certus tresor v1 enc/mac/check"). Cipher ChaCha20 (counter 1), random 96-bit nonce per save, HMAC-SHA256 tag over header + ciphertext, checked BEFORE decrypt. `CHK` separates "wrong password" from "damaged". Return codes `F_*`. API: `vault_seal`, `vault_seal_argon2`, `vault_open`, `vault_rewrap`, `vault_check_header`, `vault_key_cached`, `vault_forget_keys`. | **Yes** — the container logic, the labels (on-disk format, must never change), the limits. |
| Certus vault tests | Certus `tools/vault/`: `against.py` (second implementation in Python), `kdf-vectors.json` + `kdf_vectors_test.sh`, `argon2_test.sh`, `argon_vault_test.py`, `aes256_test.sh`, `bw_encrypted_test.py`, `unreadable.sh` | Cross-checked against hashlib / `/usr/bin/argon2` / `cryptography`. | **Yes** — move with the lib. |
| Certus password store | Certus `lib/browser/pwstore.fi` (1198 lines) | Plaintext = tab-separated lines `origin TAB user TAB password`. Sealed with the vault lib. Without a main password the vault password is a random key in `~/.certus/vault.key` (protects copies only, not a same-user program). With main password: Argon2id, no key on disk. | UI/merge/import logic stays in Certus; storage moves behind the lib/vaultd. |
| Argon2id in Firn | `/root/firn/lib/std/crypto/argon2.fi` (+ `blake2b.fi`), commit `31e1696b7`, **inside the OrientOS pin** `031ec5a4` | `argon2id(pwd,pwdn,salt,saltn,secret,secretn,ad,adn,t,m_kib,lanes,out,outlen)`. Header says it was lifted from FirnChat "so that FirnChat and Certus share ONE implementation". Certus still carries its own copy. | **Yes** — Certus `vault/argon2.fi` becomes a duplicate to delete (vectors must stay identical). |
| Other Firn crypto | `std.crypto.{aes (aes256_new, CBC), gcm, chacha (aead_seal/aead_open), hkdf, hmac, sha256, sha512, random, p256 (sign, RFC 6979, DER helpers), ecdsa (verify P-256/P-384), ed25519 (public/sign/verify), x25519, big}` | `p256.fi` says "constant time by construction, not measured (dudect)". `ecdsa.fi` is verify only. | **Yes** — nothing to write for primitives. |
| CBOR | `grep -ri cbor /root/firn/lib` and OrientOS `lib/` | **No CBOR library anywhere.** | **Gap** — new Firn lib `std.cbor`. |
| OrientOS "tresor" CLI | `kernel/user/vault.fi` (509 lines, German, round SYNC) | `vault new/open/close/put/get/list`. Secrets are files `G-<name>` (name ≤ 22, **names in clear on disk**), value ≤ 512, key `K_TRESOR` from `sync.chain`, session file `/system/tresor.sit` (32 random octets, root only) with expiry. `get` writes to fd 1 only. Its own header says it is NOT the handle layer. | **Idea only** (fd-1 output, timeout session). Format and limits are too small and leak names. Becomes a thin client / is removed after migration. |
| Login PIN | `kernel/user/pin.fi` (537 lines), `docs/PIN.md` | 4–12 digits, `HMAC(device key, "osum-pin1:"user":"pin)` → PBKDF2 `$osum1$`, device key `/device/pinkey` (never backed up). Counter persisted BEFORE compare; free tries 1–4, then 60 s … 960 s, 10th wrong try disables the PIN; re-enabled by a password login or a new PIN. Clock-back safe (`seen`). API: `verify(name,pin,wait_out)`, `set`, `change`, `remove_checked`, `status`, `has_pin`, `password_ok`. **Not sealed by a TPM** (stated in the file). | **Yes** as the UV verifier and lockout counter. **No** as a key store: a stolen disk holds `/device/pinkey` and `/etc/pin` together. |
| `tools/vault/` in osum | smbios/hwid/backup round TRESOR | Device identity and backup tests; nothing to do with a secret store. | Unrelated (name clash only). |
| `kernel/user/key.fi` | round TRESOR | Data key wrapped by a passphrase, `key erase`. Header: "no authenticated cipher in this tree" (outdated: `std.crypto.chacha.aead_*` and `gcm.fi` exist now). | Concept (wrap/destroy) — superseded by slots below. |
| `kernel/app/ksiegel.fi` | round KONTO | Token seal with device key `/device/kontoschluessel`; own limits S1–S3 ("root can read the key, no TPM, crypto not audited"). | Pattern for the device-key slot; same honest limits apply. |
| Backup classes | `kernel/user/bsec.fi class_of` | `/device/` = NEVER (device key, machine identity, **TPM handles**), `/secrets/` = SECRET (encrypted backup, "the password vault and everything like it"). | **Yes** — vault files go under `/secrets/`, device keys under `/device/`. |
| Action bus identity | `docs/ACTION-BUS.md` 5.2 (AB-003) | Kernel stamps every task with a sticky ORIGIN label: `app:<name>`, `jarvis`, `compat:<app>`, `automation:<name>`, unlabelled = the signed-in user (uid 0 or the session uid). Labels only narrow; pids are never reused. Reserved bus names: `orient.*` only for an unlabelled root process. Critical actions always ask and are never granted. | **Yes** — the basis for caller identity. |
| TPM | `docs/LAPTOP-HW-FEASIBILITY.md` X7, `BLECH-BEREIT.md`, `grep tpm kernel` | No TIS/CRB driver, no TPM2 commands, no measured boot, Secure Boot off. Only comments. Whether the HP has a usable TPM is **not measured** (r2417 probes it). | Later; design must work without it. |
| Entropy | `lib/entropy/{pool,drbg,health,seedfile}.fi`, `SYS_GETRANDOM` 318 | A DRBG and health checks exist. | vaultd must refuse key generation while the kernel RNG reports "not seeded". |

---

## 2. Goals and non-goals

Goals
1. One sealed store for logins AND passkeys, used by Certus and by the system (login helper, Settings, `vaultctl`).
2. Works completely offline, with no account. Sync is an optional layer on top (`docs/PASSWORT-SYNC.md`).
3. Secrets never leave vaultd except through a narrow, identity-checked, rate-limited API. Anything an AI agent or script can reach through the action bus never contains a secret.
4. User verification (UV) happens in a prompt that vaultd owns, not in the caller.
5. One format library shared by Certus (all platforms) and OrientOS — no copy.

Non-goals (v1)
- Not a TPM driver (separate roadmap items), not biometrics, not a hardware token, not browser autofill UI (Certus), not sync.
- No protection against root on the running device (same limit as `ksiegel.fi` S1).

---

## 3. Format strategy: one Firn library

**Owner and location.** The Firn repository (`/root/firn`, MPL-2.0, like `std.crypto.*`). New directory `lib/vault/`, plus `lib/std/cbor.fi` and `lib/webauthn/` (see `authenticator.md`). Certus and OrientOS consume it through their Firn pins; OrientOS may mirror files into its `lib/` while the pin lags (the `lib/FROM-FIRN.md` mechanism, with the byte-identity check script).

**Modules**

| Module | Content |
|---|---|
| `std.cbor` | deterministic encoder (CTAP2 canonical form), strict decoder (definite lengths only, depth ≤ 8, total ≤ 64 KiB, no duplicate map keys, unknown types rejected), fuzz target |
| `vault.container` | header, key slots, body AEAD; `open_any` reads v1 (`CERTUSTRESOR`) and v2; `seal`, `rewrap`, `slot_add`, `slot_remove`, `check_header`, limit checks |
| `vault.record` | typed records (§5) on `std.cbor`; unknown fields preserved on rewrite |
| `vault.merge` | last-writer-wins by `(id, modified_ms)` with tombstones; commutative/associative/idempotent (property test as in Certus `tools/account/eigenschaften.py`) |
| `vault.migrate` | v1 plaintext (TRESOR-FORMAT §5 and the `pwstore` line format) → v2 `login` records |

The in-process users (Certus on Linux/Windows/Android, host tests) call the lib directly with a password slot. On OrientOS, Certus talks to vaultd instead (§4), and vaultd uses the same lib.

**Migration Certus → lib (P1-2)**
1. Move `vault.fi`, `vault_main.fi` and `tools/vault/*` into Firn unchanged except imports; module path `vault.vault` stays as a shim re-exporting `vault.container` for one release.
2. Delete Certus `vault/argon2.fi`; import `std.crypto.argon2`. Proof: `kdf-vectors.json`, `argon2_test.sh`, `argon_vault_test.py` stay green byte for byte. Same for `aes256.fi` → `std.crypto.aes` (`aes256_new` + CBC decrypt) with `aes256_test.sh`.
3. v1 files stay readable forever. The v1 labels (`certus tresor v1 enc/mac/check`, magic `CERTUSTRESOR`) are on-disk format and are not renamed, brand or no brand.
4. First unlock of a v1 file in vaultd (or in Certus with the new lib) writes a v2 file; the v1 file is kept as `.v1.bak` until the v2 file re-opens successfully. Same pattern as the existing PBKDF2 → Argon2id auto-rewrite.
5. The OrientOS duplicates of Argon2id (`lib/crypto/argon2.fi`, used by `dcrypt`, `cryptopen`, `kernel/crypto/kargon.fi` with an SMP path) are NOT part of this work; replacing them is a separate low-priority roadmap item.

---

## 4. vaultd architecture

```
 Certus (app:certus)      Settings / vaultctl / lock UI (unlabelled user)
        │  kernel bus                 │
        ▼                             ▼
 ┌──────────────────────────────────────────────┐   action bus (thin, no secrets)
 │ vaultd  (bus name orient.vault, root)         │◄── vault.status / vault.lock / vault.unlock
 │  policy · rate limit · unlock state · records │
 │  authn (CTAP2 engine)    prompt broker        │──► vaultprompt (fUi, top layer, input-grabbed)
 └───────┬───────────────────┬──────────────────┘
         │ vault lib          │ pin.fi verify / TPM unseal (later)
         ▼                    ▼
 /secrets/<user>/vault.vlt   /etc/pin, /device/*
```

**Process.** `/bin/vaultd`, one instance for the machine, started by the service supervisor. Runs as root because the reserved bus names `orient.*` are only granted to an unlabelled root process (`bus.fi name_ok`). Files are `root:root 0600`; the user's own processes cannot even copy the sealed file. If a later kernel change allows a dedicated service uid, vaultd moves to it without any format change.

**Per-user vaults.** One vault per uid: `/secrets/<user>/vault.vlt` (dir 0700), plus `vault.vlt.bak` (previous generation) and `state` (see §6). The vault used for a request is the vault of the uid the KERNEL stamped on the sender. Class SECRET in backups (the sealed file is safe to back up); `/device/vault*` is NEVER.

**Transport.** Kernel-bus service `orient.vault`. Frames: 1 octet op, 1 octet flags, then a deterministic CBOR map (the same codec as CTAP). Authenticator requests carry the CTAP2 CBOR request unchanged (§9 of `authenticator.md`). Open question for P1-3: maximum bus payload (the action bus notes 2 KB); the largest normal frame is a passkey record list page — paginate to ≤ 1.5 KB, or add chunking.

**Caller identity.** vaultd never believes names in the request. Per message it takes pid/uid from the kernel stamp and reads the ORIGIN label (`/proc/<pid>/status`, `Origin:`). Because labels are sticky and pids are never reused, the lookup cannot be raced (AB-003 argument).

**Client classes and rights** (file `/etc/vault/clients`, root 0600, edited only through the user class with UV; default content below):

| Caller | Allowed ops (after unlock where marked) |
|---|---|
| unlabelled, uid = signed-in user (Settings, `vaultctl`, desktop) | `status`, `create`, `unlock`/`lock`, `change_password`, `slot_*`, `list_meta`, `export_sealed`, `import`, `delete`, `allow`/`deny` clients. `reveal` (show a secret) and plaintext CSV export need UV in the prompt EVERY time. |
| `app:certus` | `pw.find(origin)` (only entries whose origin matches the page origin the browser passes), `pw.save`, `pw.update`, `pw.list_meta` (title/user only), `authn.*` (makeCredential, getAssertion, getInfo, selection). No `reveal`, no export, no enumeration of secrets. |
| `jarvis`, `automation:*`, `compat:*`, every other `app:*` | `status` only. Secret-bearing ops are hard-denied and **cannot be granted through the action bus** ("critical is never granted"). The user can add an explicit line for a named `app:<x>` in `/etc/vault/clients`; each such line is logged and shown in Settings. |
| uid of another person | nothing (their own vault only). |

**Action-bus exposure (thin).** Only `vault.status` (read), `vault.lock` (write), `vault.unlock` (critical: opens the secure prompt, returns ok/denied, never a secret) are published. There is no `vault.get`. This keeps the AI and script path structurally free of secrets.

**Rate limits.**
- Per caller label: secret-bearing requests token bucket, burst 10, refill 1 per 6 s; over the limit → error `RATE` (no prompt).
- At most ONE prompt open per caller and ONE on screen overall; new requests queue (max 4) or fail `BUSY`. Prompts time out after 60 s (matches WebAuthn timeouts).
- Wrong unlock attempts: see §6.
- Frame size limits and CBOR limits (depth 8, 64 KiB) before any parse.

**Secure prompt.** `vaultprompt` is a separate fUi process spawned by vaultd (label SYSTEM), shown as a top-layer window with input grab, like the lock screen (the `wm.set_layer` / `release+restore_geom` lessons from lockseal A-036 apply). Content it shows is built by vaultd, not by the caller: operation, relying party id / site, account name, UV method. Requirements (each gets a gate check): synthetic input from `keys`/`ui` adapters (`compat:*`, AB-008b) must be rejected while the prompt is up; screenshots of the prompt are not offered to `app:*`; no other window can overlap it. Design in the fUi design system with an HTML mockup first (Boss rule), reports/mockups/.

**Clipboard and display.** `reveal` shows the secret in the prompt window itself with a 15 s auto-hide; copying uses the system clipboard with auto-clear after 30 s (clipboard lives on the kernel bus, `docs/SYSTEMBUS.md`). Output of `vaultctl get` goes to fd 1 only (idea kept from `kernel/user/vault.fi`).

---

## 5. Container v2 and records

All integers big-endian. Brand-neutral magic (the product name is configurable; formats must not carry it).

```
off  len  field
  0    8  magic "VAULT2\0\0"
  8    2  header_len (to the end of the slots)
 10    1  slot_count (1..8)
 11    1  flags (bit0: contains passkeys)
 12    4  body_len
 16   16  vault_id (random, never changes)
 32    8  revision (monotonic, +1 per save)
 40    ·  slots[slot_count]
 ·    16  body_salt (random per save)
 ·  body_len  body = AEAD(subkey, nonce 0, aad = all octets before body_salt .. incl. salt, cbor(records)) + 16 tag
```

Body key per save: `subkey = HKDF-SHA256(salt = body_salt, ikm = VK, info = "vault2 body", 32)`. Because the subkey is unique per save, the AEAD nonce is the fixed zero nonce — no nonce-collision budget to reason about. AEAD = ChaCha20-Poly1305 (`std.crypto.chacha.aead_seal/aead_open`, RFC 8439). The tag covers the header, slots and revision, and is verified before any decryption or parse (Certus decisions 1 and 2, kept).

**VK** = 32 random octets generated at creation, never derived from a password. Slots wrap VK:

| Slot kind | Content | Notes |
|---|---|---|
| 1 `pw` | `kdf=2 (Argon2id)`, m_kib u32, t u8, lanes u8, salt16, nonce12, `AEAD(KEK, VK)` 48 octets; `KEK = Argon2id(password, salt, ...)` | Default 64 MiB × 3 × 1 (RFC 9106 second recommendation, ~1 s release build; measured in Certus). Read limits 1 GiB / 16 / 64 before allocating. Min password length 8 (Certus rule). |
| 2 `login` | like `pw`, KEK from the account password (+ device key) | Lets the vault open at sign-in with zero extra typing when the account password was typed; absent after PIN sign-in. Optional, user can disable. |
| 3 `tpm` | TPM2 sealed object holding VK; policy PolicyAuthValue (authValue = PIN-derived) + TPM dictionary-attack lockout | Only with TPM (P2). The only slot that makes a short PIN safe against a stolen disk. |
| 4 `recovery` | `AEAD(HKDF(recovery_key), VK)`; recovery key = 256 random bits shown once as 13 groups of 4 base32 characters (52 symbols = 260 bits: 256 key bits + a 4-bit check taken from SHA-256(key), so a typo is caught on entry; 12 groups would carry only 240 bits) | Printed/stored by the user; optional but offered at creation. |
| 5 `device` | VK wrapped by `/device/vaultkey` | **Reserved, not enabled by default**: a key on the same disk gives no offline protection (honest limit as `ksiegel.fi` S1). Allowed only when full-disk encryption is active (`CRYPT-BOOT.md`). |

Changing password/PIN rewrites one slot; the body is untouched. Revoking an unlock method removes the slot AND rotates VK if the old slot content may have leaked (user choice "I think it was exposed").

**Records.** Body = deterministic CBOR array of records; each record is a CBOR map with small integer keys. Unknown keys are preserved on rewrite (forward compatibility, sync between versions).

Common keys: `0` id (16 random octets), `1` type, `2` created_ms, `3` modified_ms, `4` deleted (tombstone flag; payload dropped after 90 days).

| Type | Keys |
|---|---|
| 1 `login` | `10` title, `11` origins [text] (https origins, ≥ 1), `12` username, `13` password, `14` notes, `15` totp_seed (reserved), `16` password_changed_ms |
| 2 `passkey` | `20` rp_id (≤ 253), `21` rp_name, `22` user_handle (≤ 64 octets, opaque), `23` user_name, `24` display_name, `25` credential_id (32 random octets), `26` alg (−7 ES256, −8 EdDSA), `27` private key (ES256: 32-octet scalar; EdDSA: 32-octet seed), `28` public key (cached COSE_Key), `29` sign_count u32, `30` flags: bit0 resident (discoverable), bit1 backup_eligible, bit2 backup_state, `31` uv_policy at creation (0 discouraged, 1 preferred, 2 required), `32` cred_protect (1–3), `33` last_used_ms, `34` creating origin (display only) |
| 3 `note` | `10` title, `14` text |
| 9 `meta` | device id of creator, format revision, last sealed export time (one per vault) |

Uniqueness rules: `credential_id` unique vault-wide; resident passkeys unique per `(rp_id, user_handle)` — a new makeCredential with the same pair replaces the old record (CTAP2 behaviour), the old one is kept as a tombstone with the same id so sync does not resurrect it.

Size budget: a passkey record is ~250 octets, a login ~200 + text. 1000 passkeys + 3000 logins ≈ 1 MB sealed; whole-file rewrite per change is acceptable. Saves are atomic: write `vault.vlt.new` → fsync → rename over `vault.vlt` after copying the old file to `vault.vlt.bak` → fsync directory. A save after every passkey creation is mandatory BEFORE the response goes out (a registered credential must never exist only in the RP).

**Sign counter policy.** Backup-eligible credentials report `signCount = 0` always (WebAuthn recommendation for synced credentials; avoids a write per assertion and rollback conflicts). The stored field is kept for future device-bound (TPM) credentials where a counter is meaningful.

---

**Built (r2428/r2442, lib/vault/):** `vlayout` (header, slot table, limits), `vslot` (slot wrap/unwrap), `vbody` (body AEAD), `container` (create, unlock, read_body, update, slot_add/remove/replace, file_load/file_save with `.bak` and atomic rename, mode 0600), `recovery` (Base32 13x4), `vrand` (RNG with a deterministic test mode). Exact wire details beyond the table above:
- pw/login slot (88 octets): `kind, 0, len16, kdf=2, passes, lanes, 0, kib32, salt16, nonce12, wrapped48`. KEK = Argon2id(password, salt, t=passes, m=kib, p=lanes, 32 octets).
- recovery/device slot (64 octets): `kind, 0, len16, nonce12, wrapped48`. KEK = HKDF-SHA256(salt = vault_id, ikm = 32-octet key, info = "vault2 recovery slot" or "vault2 device slot").
- Key wrap = ChaCha20-Poly1305(KEK, random nonce, aad = vault_id || slot octets before the nonce, VK) = 48 octets. The slot is bound to its vault and to its own parameters.
- tpm slot: `kind, 0, len16, opaque blob` (at most 4100 octets), VK is unsealed by the caller and passed to `read_body`.
- Body: `subkey = HKDF-SHA256(salt = body_salt, ikm = VK, info = "vault2 body")`, nonce 0, aad = header || slots || body_salt, tag verified before decrypt. Every octet of the file is authenticated: a flipped bit gives MAGIC/LENGTH/SLOTS/KDF parse errors, CRED (slot does not open) or TAG (body damaged), never plaintext.
- One slot per kind; at most 8 slots; the last slot cannot be removed; edits re-seal the body (new salt, revision + 1). A password slot needs 8+ octets, the login slot any length.
- Recovery text: 52 Base32 symbols (RFC 4648 alphabet) in 13 groups of 4 joined by "-"; decoding ignores case, "-" and spaces, rejects other characters.
- Records layer (r2429): `vcodes` (VR_* codes), `rwriter` (field collector, canonical sorted map, max 64 keys), `vrecord` (schema registry table, `validate`, accessors), `vbuild` (login/passkey/note/meta/tombstone builders, unknown keys copied), `vstore` (body = sorted array of records, put/delete/purge/resolve, search by rp_id/origin/credential id/resident pair), `vmerge`. Body keeps ids ascending; meta record id = 16 zero octets, key 40 = schema (absent = 1); stores with schema above `SCHEMA_VERSION` are readable but put/delete/merge/resolve return `VR_E_NEWER`.
- Tombstone drops every payload key (10..39) at once, keeps id/type/created/modified/unknown keys; `store_purge` removes tombstones older than 90 days.
- Merge = per-id join: higher `modified_ms`, then tombstone over live, then larger encoded bytes. Commutative, associative, idempotent (random property test). Uniqueness conflicts (same resident `(rp_id, user_handle)` or credential id under different ids) are NOT resolved in merge: lookups return the newest, `store_resolve` tombstones the losers as a normal local edit. `store_put` refuses a duplicate credential id (`VR_E_DUP`) and tombstones an older resident record with the same pair.
- VK rotation (r2449, `vrotate`): `rotate` / `rotate_file` with a dropped slot kind (0 = rekey only) verify every remaining slot secret against the old VK, create a new VK, rewrap all slots, re-seal the body, re-open to verify; the image is replaced only on success. TPM slot needs a caller-supplied new blob. `rotate_file` deletes `vault.vlt.bak` first (it still holds the old VK wrapping) and writes atomically.
- v1 reader (r2450): `v1kdf` (PBKDF2-HMAC-SHA256), `v1read` (Certus `CERTUSTRESOR` container: PBKDF2 or Argon2id header field `(kib << 8) | passes`, lanes at octet 15; limits checked before any work, CHK gives CRED, tag checked before decrypt gives TAG), `v1import` (plaintext → v2 login records; reads the Certus pwstore line format `origin TAB user TAB password LF` with `!origin` never-save marks, and the length-prefixed 7-field format of TRESOR-FORMAT §5; ids = first 16 octets of SHA-256(label || key || 0 || user) so repeated imports merge; later duplicates win; entries without origin/password or failing schema are counted as skipped), `migrate` (v1 file → v2 container with the same password, body re-opened and compared before it is returned; the v1 file is never touched or deleted).
- Cross-check: `tools/vaultlib/against_rec.py` (cbor2, canonical): record, store, tombstone, purge and merge bytes equal the Python reference; v1 files made in Python open in Firn; rotation checked by Python unwrap. vtool commands: `mklogin mknote mkmeta mkpasskey sput sdel smerge spurge sresolve scheck rotate v1open v1import v1migrate v1check`.
- Not built: `fsync` of the directory after migration, unknown-unit handling for the §5 time field (decimal text; values below 1e11 are taken as seconds).

## 6. Unlocking

State machine per vault: `LOCKED → UNLOCKED(until)`. VK lives only in vaultd memory, zeroed on lock (explicit zero fill; Firn has no mlock — note whether the kernel swaps; OrientOS has no swap file in the measured tree, to be re-checked in P1-3).

**Lock triggers:** lock screen / sign-out / suspend (S3) / idle timeout (default 15 min, setting) / `vault.lock` / vaultd restart. The existing sync-session idea (expiry) from `kernel/user/vault.fi` is reused as the idle timer.

**Unlock paths, strongest first**
1. **PIN + TPM slot** (needs P2). Prompt takes the PIN; vaultd asks the TPM to unseal VK; the TPM counts failures and locks out (DA lockout). Offline disk theft cannot brute force the PIN. After the TPM lockout the prompt says "use the main password".
2. **Login slot.** Sign-in with the account password makes `glogin` hand the password to vaultd once (kernel bus, unlabelled root caller only) → vaultd derives the login KEK and opens. After PIN sign-in this does not happen; the vault stays locked until step 1 or 3.
3. **Main password** (`pw` slot) typed in the prompt. Online attempts: free 3, then 2^n seconds (n=1.. up to 15 min) persisted in `/secrets/<user>/state` BEFORE the derivation (power-loss keeps the penalty); wall-clock set-back safe via a `seen` field (same trick as `pin.fi`). Offline guessing is bounded only by Argon2id cost.
4. **Recovery key** slot.

**PIN without TPM.** Honest answer: no key-protecting PIN. A 4–12 digit PIN with its verifier (`/etc/pin`) and device key (`/device/pinkey`) on the same disk can be brute-forced offline in seconds. Without a TPM (or FDE) the PIN is used ONLY as user verification (UV) for operations on an already unlocked vault, verified by `pin.fi verify` (online counter, back-off, 10-try disable, shared with login). Settings states this in plain words. So on an HP without a usable TPM: unlock = account password (login slot) or main password; UV = PIN.

**UV freshness.** A successful unlock by PIN/password counts as UV for the operation that triggered it. Otherwise each UV-required operation asks again; no "remember for 5 minutes" in v1.

**Lockout interplay.** `pin.fi` is the single counter for PIN UV. The 10th wrong PIN disables the PIN path everywhere (login and vault UV); a password login or setting a new PIN re-enables it (existing `password_ok` rule). vaultd never keeps its own PIN counter.

---

## 7. Backup, export, recovery

| Operation | Behaviour |
|---|---|
| System backup | `/secrets/` is class SECRET: the sealed file is backed up as is. Restoring needs a password/recovery key. `/device/*` (TPM handles, device key) is never backed up, so a restored vault on a new machine has only `pw`/`recovery` slots. |
| Sealed export | Copy of the container re-sealed with a fresh export password (`pw` slot only, no `login`/`tpm`/`device`). UV every time. Includes passkeys; this is the only way private keys leave the machine. Marks `backup_state` on the passkeys that were exported. |
| Import | Sealed vault files (v1/v2), Certus CSV importers (Chrome/Firefox/Bitwarden/1Password/KeePass, already in `pwstore.fi`). Passkeys import only from sealed containers. |
| Plaintext CSV export | Logins only, behind a critical confirmation with a warning; written by vaultd to a user-chosen path with mode 0600, never to stdout of a labelled caller. Passkeys are NEVER exported in plaintext. |
| Interchange with other providers | Possible future: FIDO Alliance credential exchange format (not evaluated here). Not planned for v1. |
| Recovery key | Optional slot 4. Loss of password AND recovery key = vault unrecoverable (no server can help, by design). |
| Crypto erase | Deleting the vault = removing the file; destroying `tpm`/`device` slots = removing those keys. Same flash caveat as `docs/CRYPTO-ERASE.md`. |

---

## 8. Threat model

| # | Attacker | Outcome / defence | Residual |
|---|---|---|---|
| A1 | Thief with the powered-off device or a disk image | Needs the password (Argon2id, slot limits checked) or recovery key. PIN does not open the vault unless a TPM slot exists. Backup copies have the same property. | Weak main password. TPM lockout state not measured. |
| A2 | Malware running as the signed-in user | Cannot read `/secrets` (root 0600). Must use the bus: `app:*` other than the allow-listed browser is denied; an unlabelled user-class program may list metadata but every `reveal`, export and every passkey signature needs a prompt on a grabbed top-layer window; rate limit and one-prompt rule stop prompt flooding. | A user-class program can wait for the user to approve a prompt that shows the operation; the user is the last line. Sandbox S-010 is the real fix. |
| A3 | Jarvis / scripts / adapters | `status` only; no grant path through the action bus; adapters cannot inject input into the prompt (gate). | A user who writes an allow line for an app takes the risk knowingly. |
| A4 | Root on the running device | Out of scope: can read vaultd memory and `/device`. Same limit as `ksiegel.fi` S1. | — |
| A5 | Malicious web page | Browser (Certus) enforces origin and rpId rules; vaultd shows the rp id in the prompt and rejects syntactically invalid rp ids; request carries the origin so vaultd re-checks suffix relation as defence in depth. | Public-suffix list handling is the browser's job. |
| A6 | Phishing look-alike domain | rp id is bound to each passkey; a wrong domain finds no credential. Passwords: `pw.find` matches origin exactly (scheme+host+port) unless the user adds an alias. | Users approving look-alikes for passwords. |
| A7 | File rollback / swap | `revision` is covered by the tag; `/secrets/<user>/state` remembers the highest seen revision and `vault_id`; a lower revision triggers a warning prompt (not silent accept). | An attacker who also rewrites `state` as root (A4). |
| A8 | Crash or power loss during save | Atomic rename with `.bak` generation; passkey response only after the fsync of the new file. | Flash translation layer lies about fsync (same caveat as CRYPTO-ERASE). |
| A9 | Memory disclosure after lock | VK and decrypted records zeroed on lock; no swap measured. | Compiler/optimizer dead-store removal — gate: read back the buffer after lock in a test guest. |
| A10 | Timing side channel | `p256.fi` is a Montgomery ladder with complete formulas and masks, "written to be constant time, not proven" (its own P2 note). Ed25519 shares the field code. | Not measured with dudect; documented limit. |
| A11 | Weak randomness | vaultd refuses to create keys until `lib/entropy` health says seeded; credential ids and keys come from `random_bytes`; P-256 nonces are RFC 6979 deterministic (hedged with fresh random). | Early-boot entropy on real hardware (HP) not measured. |
| A12 | Server / sync operator | Sees only the sealed container and metadata (`docs/PASSWORT-SYNC.md`). | Availability (overwrite/delete). |

---

## 8a. TPM probe (r2417, read-only)

- `/proc/tpm` (`kernel/diag/tpmprobe.fi`, transport `kernel/diag/tpmio.fi`): ACPI `TPM2` table (start method, control area, LAML/LASA), MMIO at `0xFED40000` (DID_VID, INTERFACE_ID, FIFO or CRB registers), then four read-only `TPM2_GetCapability` calls (fixed properties, permanent attributes, PCR banks, algorithms) over CRB or FIFO. Result is cached after the first read; no Clear, no TakeOwnership, no state-changing command.
- Start methods: 6 = MMIO (FIFO), 7 = CRB, 8 = CRB plus ACPI start (start is written to the CRB register only; the ACPI call is not made), 2 = ACPI start.
- Gate: `tools/tpm/run.sh` (QEMU + swtpm, `tpm-crb`, `tpm-tis`, counter-case without TPM = `interface=none usable=no`): 21/0.
- HP (HP-ORIENTOS): **not measured yet**. Needs a kernel feed with `/proc/tpm` and one `cat /proc/tpm`. Until then the design must work without a TPM (section 6).

## 9. Build orders (small, ordered)

Existing roadmap points keep their numbers; new ones are added (see the report). Order and dependencies:

```
 P0-1 std.cbor ─────────────┬───────────────► P3-0 lib webauthn ─┐
 P1-2a lib vault.container ─┤                                     │
 P2-1 TPM probe (r2417) ... independent                           │
                            ▼                                     ▼
 P1-2b Certus on the lib   P1-2c vault.record/merge/migrate ─► P1-3a vaultd core (+QEMU gate)
                                                                  │
                         P1-3b vaultprompt + mockup ◄─────────────┤
                         P1-3c clients policy + action-bus stubs ◄┤
                                                                  ▼
                         P2-2a UV by pin.fi        P3-1 authenticator in vaultd ─► P3-2 gate (python-fido2)
                         P2-2b TPM slot (needs P2-1)                              ─► P3-3 Certus WebAuthn (Certus job)
                         P6-1 name (Boss) ─► P6-2 Settings UI
                         P1-4 retire kernel/user/vault.fi (import G-* once)
                         P5-1 USB-HID client, P4 biometrics, P5-2 hybrid: later, independent
```

Gates (each build order names its own; all heavy runs through `/root/jarvis/bin/heavy`):
- `std.cbor`: RFC 8949 Appendix A vectors, round-trip, fuzz with mutation, differential test against `fido2.cbor` / Python `cbor2` when installed.
- `vault.container`: Certus `against.py` second implementation extended to v2; wrong password vs damaged file; header tamper (iterations/params) rejected by tag; slot add/remove/rewrap; limits; v1 files from Certus fixtures open.
- vaultd QEMU gate (`tools/vaultd/run.sh`): create/unlock/lock/list/get/put; origin matrix (certus yes, jarvis/script/other app no); rate limit; prompt singleton; lockout counter survives reboot; rollback warning; crash-in-save (kill between `.new` and rename).
- Authenticator gate: `authenticator.md` section 8.

## 8b. PIN + TPM slot (r2489, built in lib; kernel device open)
- **Wire:** `unlock pin=<hex>` (needs a `tpm` slot), `tpmenroll pin=<hex>` (vault open, seals VK to the TPM, adds/replaces the slot), `tpmdrop` (removes it). `status` adds `tpm=` (device ready), `tpmslot=`, `pinunlock=`. Errors: `nopin` (no/disabled PIN), `tpm` (device unusable), `tpmlock` (TPM dictionary-attack lockout, use the main password), `noslot`.
- **Reveal UV:** since 294aa3e4 `reveal` asks the vaultprompt confirm callback; the prompt decides how UV happens (PIN via `pin.fi` stays there).
- **Counter:** every PIN check goes through the `pin_check` hook = `pin.fi verify` (persisted counter, back-off, 10th wrong disables). vaultd keeps no PIN counter. A PIN unlock does not reset the password lockout state.
- **TPM:** `lib/tpm/` (tpmwire, tpmcmd, tpmseal): CreatePrimary (ECC P-256 SRK) + Create (keyedhash, `fixedTPM|fixedParent`, no userWithAuth, authPolicy = PolicyAuthValue digest) + Load + policy session (StartAuthSession, PolicyAuthValue) + Unseal with session HMAC; the response HMAC is verified. DA lockout is the TPM's own (`TP_E_LOCKOUT`).
- **Slot blob (`lib/vault/vtpm.fi`):** `ver(1) salt(16) priv2b pub2b`. authValue = HKDF-SHA256(salt, PIN, "vault2 tpm auth"). Changing the PIN requires `tpmenroll` again with the open vault.
- **Limits:** no session parameter encryption (VK and authValue cross the bus in clear on Create/Unseal: an interposer on the bus sees them); no PCR policy; the SRK is re-derived from the owner seed on each use.
- **Without a TPM:** `tpm_ready` is false, PIN is user verification only.
- **Kernel device:** `/dev/tpm0` (`kernel/diag/tpmdev.fi`, node in `kernel/fs/devfs.fi`, mode 0600 root, listed only when `/proc/tpm` found a usable TPM). One `write` of a complete TPM2 command (header length must equal the write length, at most 4096 octets) runs it over `tpmio` (open, exec, close); the response is kept and returned by `read` from offset 0. A failed command or missing TPM makes the write return 0. `kernel/user/vaulttpm.fi` is the vaultd transport (`exec` opens the device twice, once to write and once to read; `ready` = device opens) and sets `tpm_ready`.
- **Not done:** no GUI unlock window with a PIN field yet (only `vaultctl unlock pin=-`); HP TPM (IFX SLB9670) not measured.
- **QEMU gate:** `tools/vaultd/tpm.sh` (swtpm `tpm-tis`: enroll, PIN unlock, wrong PIN, stale PIN refused by the TPM, old PIN, drop, non-root cannot open the device; boot without TPM as counter-proof).
- **Tests:** `tools/vaultd/run.sh` (`vd_pin` mock, `vd_tpm_sw` against swtpm, skipped without swtpm), `tools/tpm/seal.sh` (swtpm: seal/unseal, wrong auth, DA lockout).

## 8c. App secrets: the Secret Service for Linux apps (r2108, built)

Linux programs keep their own passwords and keys through `org.freedesktop.secrets` (libsecret, Chromium and Electron
`safeStorage`). They land in the same vault file as everything else, but in a compartment of their own.

**Record.** `appsecret` (type 4, `lib/vault/vappsec.fi`): owner label, label, attributes (`name\0value\0` pairs, at most
4 KiB), content type, secret (at most 16 KiB). The schema version stays 1: older readers accept and keep unknown types, so
old vault files open unchanged and an older system does not lose the new records. At most 512 items per owner. No login
operation sees the type, and no app operation sees any other type.

**Trust chain.** app → dbus-daemon → `secretd` → vaultd. Identity is the kernel's origin label, never a name, an
attribute or a D-Bus header:

| step | what makes it hold |
|---|---|
| every Linux program has a label | `kernel/sched/foreignlabel.fi`: an image that gets the System V start stack is foreign and becomes `compat:<short name>.<16 hex>` at exec; the digits hash the resolved path. Before, a Linux program started from a terminal counted as the user and read every login. `compat:` is not subject to `policy.label_allows`, so sound, clipboard, windows and notifications are unchanged. |
| no program borrows another's identity | `perm.may_inspect`: tracing, `process_vm_*` and `pidfd_getfd` need the same label or an unlabelled caller |
| the bus tells the truth about its callers | `sessionbus.fi` starts the daemon, keeps its pid in a root-owned file and `secretd` compares it with the peer of its own connection. The bus starts no services: a service file in the user's directory would run under the daemon's label. |
| `secretd` is who it says | it labels itself `service:secrets`. Only an unlabelled process can take a label, so no Linux program can. portald does not do this job because it starts helper programs, which would inherit the label. |
| `secretd` asks per call | `GetConnectionUnixProcessID` for each message, answers accepted only from the bus itself; then the kernel label of that pid (pids are never reused) |
| vaultd trusts it with one thing | class BROKER: only the operations below. Status shows neither BROKER nor a labelled caller any number of entries. |

**Operations** (BROKER only, all with `owner=<label>`; hex values). Requests are at most 2047 octets, so long values
travel in parts:

| op | fields | answer |
|---|---|---|
| `apppart` | `at`, `data` | collects the text of the next request (`label=`, `attrs=`, `mime=`, `secret=` lines) |
| `appfind` | `from` | `item=<id>` lines whose attributes contain the uploaded `attrs`; `next` when there are more |
| `appread` | `id`, `from` | `total` and a window `data` of the item's text |
| `appput` | `id` or `replace` | stores the uploaded fields; `replace=1` takes the owner's item with exactly these attributes |
| `appdelete` | `id` | |
| `appunlock` | | asks the person (`vaultprompt unlock`), three tries within one deadline; creates the vault when there is none |

An id of another owner answers `notfound`, the same as an unknown one.

**Locked vault.** Storing fails with `IsLocked`; libsecret then runs the unlock prompt and tries again. Searching asks the
person itself, because "nothing found" would make Chromium create a new key and lose what the old one encrypted. A
cancelled prompt is `IsLocked`, never an empty result. After a "no" the same app is not asked again for 30 s. After
unlocking there is no question per read. The password goes from the prompt to vaultd through a pipe, never through an
argument or a log line.

**Limits, stated openly**
- Programs started from a Linux shell share that shell's label and therefore its compartment.
- The identity is the program's path: a moved or renamed program is a new app and does not see its old items.
- A same-uid program can delete the bus socket or kill the service and catch what an app newly sends. Stored items stay
  out of its reach, because vaultd never talks to it.
- An unlabelled native program of the user counts as the user (as before).
- Code injected into an app at its start (for example through `LD_PRELOAD` in the user's profile) is that app.
- Not served: encrypted D-Bus sessions (the bus is a local socket), further collections, change signals.

Gates: `foreignorigin` (`tools/secretservice/origin.sh`), `secretservice` (`tools/secretservice/qemu.sh`), `vaultlib`, `vaultd`.
