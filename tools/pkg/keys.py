import os

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import (
    Ed25519PrivateKey,
    Ed25519PublicKey,
)

SEED_LEN = 32
SIG_LEN = 64


def new_seed(path):
    seed = os.urandom(SEED_LEN)
    with open(path, "wb") as handle:
        handle.write(seed)
    return seed


def read_seed(path):
    with open(path, "rb") as handle:
        seed = handle.read()
    if len(seed) != SEED_LEN:
        raise ValueError("seed must be exactly %d bytes" % SEED_LEN)
    return seed


def public_key(seed):
    key = Ed25519PrivateKey.from_private_bytes(seed).public_key()
    return key.public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)


def sign(seed, message):
    return Ed25519PrivateKey.from_private_bytes(seed).sign(message)


def verify(public, message, signature):
    if len(signature) != SIG_LEN:
        return False
    try:
        Ed25519PublicKey.from_public_bytes(public).verify(signature, message)
    except InvalidSignature:
        return False
    return True
