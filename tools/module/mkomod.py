#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Usage:
    mkomod.py build <in.o> <out.omod> [--name NAME] [--abi N] [--seed FILE]
                    [--no-sig] [--flip-sig] [--flip-payload OFFSET]
                    [--bad-magic] [--corrupt-text N]
    mkomod.py show <file.omod>

Broken variants (for gates):
    --no-sig              all-zero signature
    --flip-sig            flip one bit of the signature
    --flip-payload OFF    flip the payload byte at OFF after signing
    --bad-magic           break the magic after signing
    --corrupt-text N      overwrite N bytes INSIDE the program text with
                          0xCC (int3) before signing
"""
import hashlib
import struct
import subprocess
import sys
import os

# -I (used by most callers) drops the script dir from sys.path.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import signkey  # noqa: E402

MAGIC = b"OSUMMOD\n"
FORMAT = 1
HDR = 64
SIGLEN = 64
INT3 = 0xCC
# The ps2 mouse init runs right after load, so corrupting it is what makes
# the --corrupt-text gate actually execute the bad bytes.
CORRUPT_TARGETS = ("ps2m__init_inner", "ps2m__init")


def ed25519_sign(seed: bytes, msg: bytes) -> bytes:
    results = []
    try:
        from cryptography.hazmat.primitives.asymmetric.ed25519 import (
            Ed25519PrivateKey)
        sk = Ed25519PrivateKey.from_private_bytes(seed)
        results.append(("cryptography", sk.sign(msg)))
    except ImportError:
        pass
    try:
        import nacl.signing
        sk = nacl.signing.SigningKey(seed)
        results.append(("pynacl", bytes(sk.sign(msg).signature)))
    except ImportError:
        pass
    if not results:
        sys.exit("mkomod: neither `cryptography` nor `pynacl` is installed")
    if len(results) > 1 and results[0][1] != results[1][1]:
        sys.exit("mkomod: %s and %s disagree -- one of them is broken"
                 % (results[0][0], results[1][0]))
    return results[0][1]


def pubkey(seed: bytes) -> bytes:
    from cryptography.hazmat.primitives.asymmetric.ed25519 import (
        Ed25519PrivateKey)
    from cryptography.hazmat.primitives import serialization
    sk = Ed25519PrivateKey.from_private_bytes(seed)
    return sk.public_key().public_bytes(serialization.Encoding.Raw,
                                        serialization.PublicFormat.Raw)


def strip_debug(path: str) -> bytes:
    tmp = path + ".stripped"
    r = subprocess.run(["objcopy", "--strip-debug", path, tmp],
                       capture_output=True)
    if r.returncode != 0:
        sys.exit("mkomod: objcopy: " + r.stderr.decode()[:200])
    data = open(tmp, "rb").read()
    os.unlink(tmp)
    return data


def section_headers(elf: bytes):
    shoff = struct.unpack_from("<Q", elf, 0x28)[0]
    shent = struct.unpack_from("<H", elf, 0x3A)[0]
    shnum = struct.unpack_from("<H", elf, 0x3C)[0]
    shstrndx = struct.unpack_from("<H", elf, 0x3E)[0]
    return shoff, shent, shnum, shstrndx


def section_name(elf: bytes, i: int) -> str:
    shoff, shent, _shnum, shstrndx = section_headers(elf)
    stroff = struct.unpack_from("<Q", elf, shoff + shstrndx * shent + 24)[0]
    off = struct.unpack_from("<I", elf, shoff + i * shent)[0]
    return elf[stroff + off:elf.index(b"\0", stroff + off)].decode()


def text_index(elf: bytes):
    _shoff, _shent, shnum, _shstrndx = section_headers(elf)
    return next((i for i in range(shnum) if section_name(elf, i) == ".text"),
                None)


def text_range(elf: bytes):
    i = text_index(elf)
    if i is None:
        sys.exit("mkomod: no .text in the object file")
    shoff, shent, _shnum, _shstrndx = section_headers(elf)
    sh = shoff + i * shent
    return (struct.unpack_from("<Q", elf, sh + 24)[0],
            struct.unpack_from("<Q", elf, sh + 32)[0])


def func_in_text(elf: bytes, suffix: str):
    shoff, shent, shnum, _shstrndx = section_headers(elf)
    text_i = text_index(elf)
    for i in range(shnum):
        sh = shoff + i * shent
        if struct.unpack_from("<I", elf, sh + 4)[0] != 2:  # SHT_SYMTAB
            continue
        so = struct.unpack_from("<Q", elf, sh + 24)[0]
        sz = struct.unpack_from("<Q", elf, sh + 32)[0]
        link = struct.unpack_from("<I", elf, sh + 40)[0]
        stro = struct.unpack_from("<Q", elf, shoff + link * shent + 24)[0]
        for e in range(so, so + sz, 24):
            nm, info, _o, shndx, value, size = struct.unpack_from(
                "<IBBHQQ", elf, e)
            if (info & 0xF) not in (0, 2) or shndx != text_i:
                continue
            name = elf[stro + nm:elf.index(b"\0", stro + nm)].decode()
            if name.endswith(suffix):
                return value, size
    return None


def corrupt_text(payload: bytearray, count: int):
    off, length = text_range(bytes(payload))
    begin = off + length // 2
    target = None
    for suffix in CORRUPT_TARGETS:
        target = target or func_in_text(bytes(payload), suffix)
    if target is not None:
        value, size = target
        begin = off + value + (min(16, max(size // 2, 1)) if size else 16)
    for k in range(count):
        payload[begin + k] = INT3


FLAG_OPTIONS = {"--no-sig": "no_sig", "--flip-sig": "flip_sig",
                "--bad-magic": "bad_magic"}
VALUE_OPTIONS = {"--name": ("name", str), "--abi": ("abi", int),
                 "--seed": ("seed_path", str),
                 "--flip-payload": ("flip_payload", int),
                 "--corrupt-text": ("corrupt_text", int)}


def parse_build_args(argv):
    opts = {"name": "unnamed", "abi": 1,
            "seed_path": signkey.default_seed_path(), "no_sig": False,
            "flip_sig": False, "flip_payload": -1, "bad_magic": False,
            "corrupt_text": 0}
    i = 0
    while i < len(argv):
        arg = argv[i]
        if arg in FLAG_OPTIONS:
            opts[FLAG_OPTIONS[arg]] = True
            i += 1
        elif arg in VALUE_OPTIONS and i + 1 < len(argv):
            key, conv = VALUE_OPTIONS[arg]
            opts[key] = conv(argv[i + 1])
            i += 2
        else:
            sys.exit("mkomod: unknown or incomplete option " + arg)
    return opts


def make_header(name: str, abi: int, payload_len: int) -> bytearray:
    header = bytearray(HDR)
    header[0:8] = MAGIC
    struct.pack_into("<I", header, 8, FORMAT)
    struct.pack_into("<I", header, 12, abi)
    struct.pack_into("<Q", header, 16, payload_len)
    struct.pack_into("<Q", header, 24, 0)
    raw_name = name.encode()[:31]
    header[32:32 + len(raw_name)] = raw_name
    return header


def build(argv):
    if len(argv) < 2:
        sys.exit(__doc__)
    in_path, out_path = argv[0], argv[1]
    opts = parse_build_args(argv[2:])
    seed = signkey.read_seed(opts["seed_path"])

    payload = bytearray(strip_debug(in_path))
    if opts["corrupt_text"] > 0:
        corrupt_text(payload, opts["corrupt_text"])
    header = make_header(opts["name"], opts["abi"], len(payload))
    sig = bytearray(ed25519_sign(seed, bytes(header) + bytes(payload)))

    # Everything below breaks an already signed module on purpose.
    if opts["flip_payload"] >= 0:
        payload[opts["flip_payload"]] ^= 0xFF
    if opts["no_sig"]:
        sig = bytearray(SIGLEN)
    if opts["flip_sig"]:
        sig[0] ^= 0x01
    if opts["bad_magic"]:
        header[0] = 0x58

    data = bytes(header) + bytes(payload) + bytes(sig)
    open(out_path, "wb").write(data)
    print("%s (%d bytes: header %d, payload %d, signature %d), abi=%d, "
          "name=%s, sha256=%s"
          % (out_path, len(data), HDR, len(payload), SIGLEN, opts["abi"],
             opts["name"], hashlib.sha256(data).hexdigest()[:16]))
    return 0


def show(argv):
    if not argv:
        sys.exit(__doc__)
    d = open(argv[0], "rb").read()
    if len(d) < HDR + SIGLEN:
        sys.exit("mkomod: file too short")
    print("magic     %r" % d[0:8])
    print("format    %d" % struct.unpack_from("<I", d, 8)[0])
    print("abi       %d" % struct.unpack_from("<I", d, 12)[0])
    n = struct.unpack_from("<Q", d, 16)[0]
    print("payload   %d" % n)
    print("name      %s" % d[32:64].split(b"\0")[0].decode())
    print("length    %d (expected %d)" % (len(d), HDR + n + SIGLEN))
    seed_path = signkey.default_seed_path()
    if os.path.exists(seed_path):
        seed = signkey.read_seed(seed_path)
        from cryptography.hazmat.primitives.asymmetric.ed25519 import (
            Ed25519PublicKey)
        pk = Ed25519PublicKey.from_public_bytes(pubkey(seed))
        try:
            pk.verify(d[HDR + n:HDR + n + SIGLEN], d[0:HDR + n])
            print("signature valid")
        except Exception:
            print("signature  INVALID")
    return 0


COMMANDS = {"build": build, "show": show}


def main(argv):
    if len(argv) < 2 or argv[1] not in COMMANDS:
        print(__doc__)
        return 1
    return COMMANDS[argv[1]](argv[2:])


if __name__ == "__main__":
    sys.exit(main(sys.argv))
