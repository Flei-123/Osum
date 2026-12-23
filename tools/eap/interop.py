#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""The same RADIUS server setups against the lib/eap peer and, when available, against
wpa_supplicant's EAP code (eapol_test, same hostapd): outer identity rules, realm and
domain forms, long certificate chains, a TLS 1.2 only server.

The packets of the logins also feed the trace checks (trace_check.py).

usage: interop.py <peer oracle> <trace oracle> <cert dir>
EAPOL_TEST=<path> (or eapol_test in PATH) adds the comparison; without it only our peer runs.
Last line "interop: <ok> ok, <bad> bad"; exit 0 = all OK.
"""
import os, shutil, subprocess, sys, tempfile, time

import radius_relay as relay
import trace_check

# hostapd knows no suffix wildcard: "realm required" = only this outer identity is let in.
REALM_USERS = f'"{relay.ANON}" PEAP,TTLS\n' + relay.phase2_line(relay.USER, relay.PASSWORD)
DOMAIN_USER = "HTL\\alice"
DOMAIN_USERS = ('* PEAP,TTLS\n' + relay.phase2_line(DOMAIN_USER, relay.PASSWORD))
TLS12_ONLY = "tls_flags=[DISABLE-TLSv1.0][DISABLE-TLSv1.1][DISABLE-TLSv1.3]\n"
SUCCESS, REFUSED_NAME = "success", "refused-name"


class Case:
    def __init__(self, name, want, user=relay.USER, anon=None, users=relay.DEFAULT_USERS,
                 cert="server.pem", extra="", method="peap", trace=()):
        self.name, self.want, self.user, self.anon = name, want, user, anon
        self.users, self.cert, self.extra, self.method = users, cert, extra, method
        self.trace = trace


CASES = [
    Case("server wants a realm: bare user name as outer identity is refused", REFUSED_NAME,
         users=REALM_USERS, trace=["tx response identity", "outer=plain", "rx failure id=", "len=4"]),
    Case("server wants a realm: anonymous@realm as outer identity logs in", SUCCESS,
         anon=relay.ANON, users=REALM_USERS, trace=["outer=anonymous-with-realm"]),
    Case("DOMAIN\\user logs in over PEAP", SUCCESS, user=DOMAIN_USER, users=DOMAIN_USERS),
    Case("DOMAIN\\user logs in over TTLS/MSCHAPv2", SUCCESS, user=DOMAIN_USER, users=DOMAIN_USERS,
         method="ttls-mschapv2"),
    Case("long certificate chain in 400 octet fragments", SUCCESS, cert="chain.pem",
         extra="fragment_size=400\n",
         trace=["client_hello", "server_hello", "certificate certs=2", "server_hello_done",
                "client_key_exchange", "change_cipher_spec", "handshake(encrypted)", " fragment=",
                "application_data=", "rx success"]),
    Case("long certificate chain in default size fragments", SUCCESS, cert="chain.pem"),
    Case("TLS 1.2 only server", SUCCESS, extra=TLS12_ONLY, trace=["certificate certs=2", "peap id="]),
    Case("TLS 1.2 only server over TTLS/PAP", SUCCESS, extra=TLS12_ONLY, method="ttls"),
]


def ours(oracle, certs, port, case):
    anon = case.anon or "-"
    # no CA and no pin: the chain check has its own cases in radius_relay.py
    args = [case.method, case.user, relay.PASSWORD, anon, "0", str(int(time.time())), "-", "-", "-", "0"]
    words, final, msk = relay.converse(oracle, port, args)
    if words[0] == "SUCCESS" and final == relay.ACCESS_ACCEPT and words[1] == msk.hex():
        return SUCCESS
    if words[:2] == ["FAILURE", str(relay.FAIL_IDENTITY)]:
        return REFUSED_NAME
    return " ".join(words[:3])


def wpa_supplicant(binary, work, port, case):
    phase2 = {"peap": "auth=MSCHAPV2", "ttls": "auth=PAP", "ttls-mschapv2": "auth=MSCHAPV2"}
    quoted = lambda s: '"' + s + '"'
    lines = ["key_mgmt=WPA-EAP", "eap=" + case.method.split("-")[0].upper(),
             "identity=" + quoted(case.user), "password=" + quoted(relay.PASSWORD),
             "phase2=" + quoted(phase2[case.method])]
    if case.anon:
        lines.append("anonymous_identity=" + quoted(case.anon))
    conf = os.path.join(work, "supplicant.conf")
    with open(conf, "w") as f:
        f.write("network={\n" + "\n".join(lines) + "\n}\n")
    run = subprocess.run([binary, "-c", conf, "-a", "127.0.0.1", "-p", str(port), "-s",
                          relay.SECRET.decode(), "-t", "8"], capture_output=True, text=True, timeout=20)
    if run.returncode == 0:
        return SUCCESS
    # Refused before any method: the server never proposed one.
    if "CTRL-EVENT-EAP-PROPOSED-METHOD" not in run.stdout and "EAP-Failure" in run.stdout:
        return REFUSED_NAME
    return "failed"


def run_case(oracle, certs, binary, case):
    work = tempfile.mkdtemp(prefix="eapinterop.")
    port = relay.free_port()
    hostapd = relay.start_hostapd(work, certs, port, case.users, case.cert, case.extra)
    try:
        got = ours(oracle, certs, port, case)
        packets = relay.converse.packets
        reference = wpa_supplicant(binary, work, port, case) if binary else None
    finally:
        hostapd.terminate()
        hostapd.wait(timeout=5)
        shutil.rmtree(work, ignore_errors=True)
    return got, reference, packets


def main():
    oracle, tracer, certs = sys.argv[1], sys.argv[2], sys.argv[3]
    binary = os.environ.get("EAPOL_TEST") or shutil.which("eapol_test")
    ok = bad = 0

    def check(name, good, info=""):
        nonlocal ok, bad
        if good:
            ok += 1
            print(f"  OK    {name}")
        else:
            bad += 1
            print(f"  FAIL  {name}: {info}")

    trace_check.form_checks(tracer, check)
    for case in CASES:
        got, reference, packets = run_case(oracle, certs, binary, case)
        note = "" if reference is None else f" (wpa_supplicant: {reference})"
        check(case.name + note, got == case.want and reference in (None, case.want),
              f"peer={got} want={case.want}")
        if case.trace:
            trace_check.conversation_check(tracer, check, case.name, packets, case.trace)
    print(f"interop: {ok} ok, {bad} bad" + ("" if binary else " (no eapol_test, comparison skipped)"))
    return 0 if bad == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
