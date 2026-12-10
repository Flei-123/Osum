# SPDX-License-Identifier: GPL-2.0-only
# SAE side of the join harness: a fake WPA3 AP built on the sae_ref model.
# The station draws SNonce || rand || mask from the fixed stream below, so
# its commit and confirm are known in advance and the AP replies can be
# precomputed (the harness has no live AP).
import struct

from gegenstelle import Authenticator, ptk_ableiten, set_eapol_mic
import sae_ref as sr

STA_RAND = int("992465fd3daa3c60aa6565b7f62a2a7f2e12dd12f198faf4fbed89d7ff1ace94", 16)
STA_MASK = int("9507a90f777a044d6a0830b91ea3d5dd70bece44e1acffb86983b5e1bf9fb322", 16)
AP_RAND = int("1c2f4e5d6b7a8998a7b6c5d4e3f2011f2e3d4c5b6a798897a6b5c4d3e2f10102", 16)
TOKEN = bytes.fromhex("a1b2c3d4e5f60718293a4b5c6d7e8f90")
STATUS_H2E = 126
STATUS_TOKEN = 76
GROUP = struct.pack("<H", 19)
# RSN IE with AKM 8 (SAE) and MFPC; the station mirrors it in its assoc.
RSN_SAE = bytes.fromhex("30140100000fac040100000fac040100000fac088000")
RSNXE_H2E = bytes([244, 1, 0x20])


def auth_hdr(seq, status):
    return struct.pack("<HHH", 3, seq, status)


def point(e):
    return sr.be(e[0]) + sr.be(e[1])


def pwe_for(mac, bssid, ssid, pw, h2e):
    if h2e:
        return sr.pwe_h2e(sr.pt_h2e(ssid, pw, b""), mac, bssid)
    return sr.pwe_hnp(mac, bssid, pw)


class SaeAuthenticator(Authenticator):
    """4-way for AKM 8: PMK from SAE, KDF-SHA256, AES-CMAC, key descriptor version 0."""

    def __init__(self, ssid, aa, spa, pmk, **kw):
        super().__init__(ssid, b"unused-passphrase", aa, spa, sha256=True, **kw)
        self.pmk = pmk
        self.rsn_ie = RSN_SAE

    @staticmethod
    def version0(frame):
        ki = struct.unpack(">H", frame[5:7])[0] & 0xFFF8
        return frame[:5] + struct.pack(">H", ki) + frame[7:]

    def nachricht1(self):
        return self.version0(super().nachricht1())

    def nachricht3(self):
        f = self.version0(super().nachricht3())
        if "mic3_falsch" in self.boese:
            return f
        return set_eapol_mic(f, self.kck, True)[0]


class SaeExchange:
    def __init__(self, mac, bssid, ssid, sta_pw, ap_pw, h2e):
        self.h2e = h2e
        self.status = STATUS_H2E if h2e else 0
        sta_pwe = pwe_for(mac, bssid, ssid, sta_pw, h2e)
        ap_pwe = pwe_for(mac, bssid, ssid, ap_pw, h2e)
        self.s1, self.e1 = sr.commit(sta_pwe, STA_RAND, STA_MASK)
        self.s2, self.e2 = sr.commit(ap_pwe, AP_RAND, sr.AP_MASK)
        kck_sta, _, _ = sr.keys(sta_pwe, STA_RAND, self.s1, self.s2, self.e2)
        kck_ap, self.pmk, _ = sr.keys(ap_pwe, AP_RAND, self.s2, self.s1, self.e1)
        self.sta_confirm = sr.confirm(kck_sta, 1, self.s1, self.e1, self.s2, self.e2)
        self.ap_confirm = sr.confirm(kck_ap, 1, self.s2, self.e2, self.s1, self.e1)

    def rand_stream(self, snonce):
        return snonce + sr.be(STA_RAND) + sr.be(STA_MASK)

    def ap_commit_body(self):
        return auth_hdr(1, self.status) + GROUP + sr.be(self.s2) + point(self.e2)

    def ap_confirm_body(self):
        return auth_hdr(2, 0) + struct.pack("<H", 1) + self.ap_confirm

    def token_body(self):
        tok = bytes([255, len(TOKEN) + 1, 93]) + TOKEN if self.h2e else TOKEN
        return auth_hdr(1, STATUS_TOKEN) + GROUP + tok

    def sta_commit_body(self, token=False):
        body = auth_hdr(1, self.status) + GROUP
        if token and not self.h2e:
            body += TOKEN
        body += sr.be(self.s1) + point(self.e1)
        if token and self.h2e:
            body += bytes([255, len(TOKEN) + 1, 93]) + TOKEN
        return body

    def sta_confirm_body(self):
        return auth_hdr(2, 0) + struct.pack("<H", 1) + self.sta_confirm


def sae_beacon(base_beacon, h2e):
    return base_beacon + RSN_SAE + (RSNXE_H2E if h2e else b"")


def eapol_pair(ssid, bssid, mac, pmk, anonce, snonce, gtk):
    ap = SaeAuthenticator(ssid, bssid, mac, pmk, anonce=anonce, gtk=gtk)
    m1 = ap.nachricht1()
    ap.snonce = snonce
    ap.ptk = ptk_ableiten(pmk, bssid, mac, anonce, snonce, True)
    return m1, ap.nachricht3(), ap.ptk[32:48]
