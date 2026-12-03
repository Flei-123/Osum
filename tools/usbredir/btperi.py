import os
import re
import struct
import time

from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

HERE = os.path.dirname(os.path.abspath(__file__))
HOGDATA = os.path.join(HERE, '..', 'bt', 'hogdata.fi')
CID_ATT = 4
CID_SMP = 6
ATT_MTU = 185
KEY_DIST_DELAY = 0.4
NOTIFY_DELAY = 0.8
EDIV = 0x1234
SERVICE_END = 0x0D
ERR_NOT_FOUND = 0x0A
ERR_INVALID_OFFSET = 0x07
ERR_INVALID_HANDLE = 0x01


def combo_map():
    text = open(HOGDATA).read()
    body = re.search(r'let c: \[u8; 134\] = \[(.*?)\]', text, re.S).group(1)
    return bytes(int(x, 16) for x in re.findall(r'0x([0-9a-fA-F]{2})', body))


def e128(key, data):
    c = Cipher(algorithms.AES(key[::-1]), modes.ECB()).encryptor()
    return (c.update(data[::-1]) + c.finalize())[::-1]


def xor16(a, b):
    return bytes(x ^ y for x, y in zip(a, b))


def c1(k, r, preq, pres, iat, ia, rat, ra):
    p1 = bytes([iat, rat]) + preq + pres
    p2 = ra + ia + bytes(4)
    return e128(k, xor16(e128(k, xor16(r, p1)), p2))


def s1(k, r1, r2):
    return e128(k, r2[:8] + r1[:8])


def build_db():
    return {
        0x01: (0x2800, bytes([0x12, 0x18])),
        0x02: (0x2803, bytes([0x02, 0x03, 0x00, 0x4B, 0x2A])),
        0x03: (0x2A4B, combo_map()),
        0x04: (0x2803, bytes([0x12, 0x05, 0x00, 0x4D, 0x2A])),
        0x05: (0x2A4D, bytes(7)),
        0x06: (0x2902, bytes(2)),
        0x07: (0x2908, bytes([2, 1])),
        0x08: (0x2803, bytes([0x12, 0x09, 0x00, 0x4D, 0x2A])),
        0x09: (0x2A4D, bytes(8)),
        0x0A: (0x2902, bytes(2)),
        0x0B: (0x2908, bytes([1, 1])),
        0x0C: (0x2803, bytes([0x02, 0x0D, 0x00, 0x4A, 0x2A])),
        0x0D: (0x2A4A, bytes([0x11, 0x01, 0x00, 0x02])),
    }


class BtPeri:
    def __init__(self, log, own_addr, reject=False):
        self.log = log
        self.own_addr = own_addr
        self.db = build_db()
        self.ltk = os.urandom(16)
        self.rand = os.urandom(8)
        self.bonded = False
        self.reject_pairing = reject
        self.reset_link()

    def reset_link(self):
        self.handle = 0
        self.peer = b''
        self.peer_type = 0
        self.preq = b''
        self.pres = b''
        self.mconf = b''
        self.srand = b''
        self.stk = b''
        self.encrypted = False
        self.notified = False
        self.out = []
        self.completed = 0

    def connected(self, handle, peer, peer_type):
        self.reset_link()
        self.handle = handle
        self.peer = peer
        self.peer_type = peer_type

    def queue(self, cid, payload, delay=0.0):
        l2 = struct.pack('<HH', len(payload), cid) + payload
        pkt = struct.pack('<HH', (self.handle & 0x0FFF) | 0x2000, len(l2)) + l2
        self.out.append((time.time() + delay, pkt))

    def ready_packets(self):
        now = time.time()
        ready = [p for t, p in self.out if t <= now]
        self.out = [(t, p) for t, p in self.out if t > now]
        return ready

    def acl_in(self, data):
        if len(data) < 8:
            return
        plen = struct.unpack_from('<H', data, 2)[0]
        l2len, cid = struct.unpack_from('<HH', data, 4)
        payload = data[8:8 + l2len]
        self.completed += 1
        if plen != l2len + 4:
            self.log('btperi: bad acl length')
            return
        if cid == CID_SMP:
            self.smp(payload)
        elif cid == CID_ATT:
            self.att(payload)

    def smp(self, p):
        if not p:
            return
        op = p[0]
        if op == 1:
            self.preq = bytes(p[:7])
            if self.reject_pairing:
                self.queue(CID_SMP, bytes([5, 0x05]))
                self.log('btperi: pairing refused')
                return
            self.pres = bytes([2, 3, 0, 0x01, 16, 0, 0x01])
            self.queue(CID_SMP, self.pres)
        elif op == 3:
            self.mconf = bytes(p[1:17])
            self.srand = os.urandom(16)
            conf = c1(bytes(16), self.srand, self.preq, self.pres, 0, self.own_addr, self.peer_type, self.peer)
            self.queue(CID_SMP, bytes([3]) + conf)
        elif op == 4:
            mrand = bytes(p[1:17])
            want = c1(bytes(16), mrand, self.preq, self.pres, 0, self.own_addr, self.peer_type, self.peer)
            if want != self.mconf:
                self.log('btperi: initiator confirm mismatch')
                self.queue(CID_SMP, bytes([5, 0x04]))
                return
            self.stk = s1(bytes(16), self.srand, mrand)
            self.queue(CID_SMP, bytes([4]) + self.srand)
            self.log('btperi: pairing random exchange ok')
        else:
            self.log('btperi: unexpected smp op %d' % op)

    def encryption_request(self, key, rand, ediv):
        if self.bonded and key == self.ltk and rand == self.rand and ediv == EDIV:
            return 'ltk'
        if self.stk and key == self.stk and rand == bytes(8) and ediv == 0:
            return 'stk'
        return None

    def encryption_on(self, how):
        self.encrypted = True
        if how == 'stk':
            self.bonded = True
            self.queue(CID_SMP, bytes([6]) + self.ltk, KEY_DIST_DELAY)
            self.queue(CID_SMP, bytes([7]) + struct.pack('<H', EDIV) + self.rand, KEY_DIST_DELAY)
            self.log('btperi: key distribution queued')

    def err(self, op, handle, code):
        return bytes([1, op]) + struct.pack('<HB', handle, code)

    def att(self, p):
        if not p:
            return
        op = p[0]
        if op == 0x02:
            rsp = bytes([3]) + struct.pack('<H', ATT_MTU)
        elif op == 0x10:
            rsp = self.read_group(p)
        elif op == 0x08:
            rsp = self.read_type(p)
        elif op == 0x04:
            rsp = self.find_info(p)
        elif op in (0x0A, 0x0C):
            rsp = self.read(p)
        elif op == 0x12:
            rsp = self.write(p)
        else:
            rsp = self.err(op, 0, 0x06)
        self.queue(CID_ATT, rsp)

    def read_group(self, p):
        start, end, uuid = struct.unpack_from('<HHH', p, 1)
        if start <= 1 and uuid == 0x2800:
            return bytes([0x11, 6]) + struct.pack('<HH', 1, SERVICE_END) + self.db[1][1]
        return self.err(0x10, start, ERR_NOT_FOUND)

    def read_type(self, p):
        start, end, uuid = struct.unpack_from('<HHH', p, 1)
        rows = [struct.pack('<H', h) + v for h, (u, v) in sorted(self.db.items()) if u == uuid and uuid == 0x2803 and start <= h <= end]
        if not rows:
            return self.err(0x08, start, ERR_NOT_FOUND)
        return bytes([9, 7]) + b''.join(rows[:(ATT_MTU - 2) // 7])

    def find_info(self, p):
        start, end = struct.unpack_from('<HH', p, 1)
        rows = [struct.pack('<HH', h, u) for h, (u, v) in sorted(self.db.items()) if start <= h <= end]
        if not rows:
            return self.err(0x04, start, ERR_NOT_FOUND)
        return bytes([5, 1]) + b''.join(rows[:(ATT_MTU - 2) // 4])

    def read(self, p):
        handle = struct.unpack_from('<H', p, 1)[0]
        if handle not in self.db:
            return self.err(p[0], handle, ERR_INVALID_HANDLE)
        value = self.db[handle][1]
        if p[0] == 0x0A:
            return bytes([0x0B]) + value[:ATT_MTU - 1]
        offset = struct.unpack_from('<H', p, 3)[0]
        if offset > len(value):
            return self.err(0x0C, handle, ERR_INVALID_OFFSET)
        return bytes([0x0D]) + value[offset:offset + ATT_MTU - 1]

    def write(self, p):
        handle = struct.unpack_from('<H', p, 1)[0]
        value = bytes(p[3:])
        if handle not in self.db:
            return self.err(0x12, handle, ERR_INVALID_HANDLE)
        uuid = self.db[handle][0]
        self.db[handle] = (uuid, value)
        if uuid == 0x2902 and value[:1] == b'\x01':
            self.log('btperi: notifications enabled handle %d' % handle)
            if handle == 0x0A and not self.notified:
                self.notified = True
                self.send_samples()
        return bytes([0x13])

    def send_samples(self):
        mouse = bytes([0, 0, 0x0A, 0xA0, 0xFF, 0, 0])
        self.queue(CID_ATT, bytes([0x1B, 0x05, 0]) + mouse, NOTIFY_DELAY)
        press = bytes([0, 0, 0x04, 0, 0, 0, 0, 0])
        self.queue(CID_ATT, bytes([0x1B, 0x09, 0]) + press, NOTIFY_DELAY + 0.2)
        self.queue(CID_ATT, bytes([0x1B, 0x09, 0]) + bytes(8), NOTIFY_DELAY + 0.4)
        self.log('btperi: samples queued')
