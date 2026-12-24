# SPDX-License-Identifier: GPL-2.0-only
"""Checks on the EAP trace (lib/eap/trace.fi): no identity or password ever appears, the outer
identity is named by its form, the plaintext TLS handshake is named."""
import subprocess

import radius_relay as relay


def render(oracle, packets):
    args = [("t" if sent else "r") + data.hex() for sent, data in packets]
    return subprocess.run([oracle] + args, check=True, capture_output=True).stdout.decode()


def leaks(text, secrets):
    """Secrets (name, password, anonymous identity) found in the trace, as text or as hex."""
    # the form labels are the one place the word "anonymous" belongs
    low = text.lower().replace("outer=anonymous-with-realm", "").replace("outer=anonymous", "")
    return [s for s in secrets if s and (s.lower() in low or s.encode().hex() in low)]


def identity_response(name):
    body = name.encode()
    return bytes([2, 1, 0, 5 + len(body), 1]) + body


FORMS = [
    ("alice", "outer=plain"),
    ("anonymous", "outer=anonymous"),
    ("Anonymous@htl.test", "outer=anonymous-with-realm"),
    ("alice@htl.test", "outer=with-realm"),
    ("HTL\\alice", "outer=domain-prefix"),
    ("alice ", "outer=plain outer-has-outside-space"),
    ("", "outer=empty"),
]


def form_checks(oracle, check):
    for name, want in FORMS:
        text = render(oracle, [(True, identity_response(name))]).strip()
        check(f"identity {name!r} is traced as {want}", text.endswith(" " + want) and not leaks(text, [name]),
              repr(text))
    broken = render(oracle, [(False, b"\x01\x02\xff\xff\x19")]).strip()
    check("a packet with a lying length is named, not parsed", broken == "rx malformed len=5", repr(broken))


def conversation_check(oracle, check, name, packets, want):
    """`want`: substrings the trace of a whole recorded login must contain."""
    text = render(oracle, packets)
    secrets = [relay.USER, relay.PASSWORD, relay.ANON, "anonymous", "alice"]
    missing = [w for w in want if w not in text]
    check(f"trace of {name}: handshake named, no name or password", not missing and not leaks(text, secrets),
          f"missing={missing} leaked={leaks(text, secrets)}")
