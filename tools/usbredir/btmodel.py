import struct
import sys
import os
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

OP_SET_EVENT_MASK = 0x0C01
OP_RESET = 0x0C03
OP_VERSION = 0x1001
OP_ADDR = 0x1009
OP_INQUIRY_MODE = 0x0C45
OP_INQUIRY = 0x0401
OP_INQUIRY_CANCEL = 0x0402
OP_LE_SCAN_PARAMS = 0x200B
OP_LE_SCAN_ENABLE = 0x200C
OP_LE_CREATE_CONN = 0x200D
OP_LE_CREATE_CONN_CANCEL = 0x200E
OP_DISCONNECT = 0x0406
OP_LE_START_ENC = 0x2019
OP_INTEL_SECURE_SEND = 0xFC09
EV_ENC_CHANGE = 0x08
EV_COMPLETED = 0x13
EV_DISCONNECT_COMPLETE = 0x05

EV_INQUIRY_COMPLETE = 0x01
EV_INQUIRY_RESULT = 0x02
EV_COMMAND_COMPLETE = 0x0E
EV_COMMAND_STATUS = 0x0F
EV_INQUIRY_RSSI = 0x22
EV_EXTENDED = 0x2F
EV_LE_META = 0x3E
LE_MASK_BIT = 61
CROWD_SIZE = 70  # more than the kernel table holds, so the mouse has to push an entry out

USB_RT_ENDPOINT_OUT = 0x02
USB_REQ_CLEAR_FEATURE = 1
USB_FEATURE_HALT = 0
INTEL_MODES = {'intel': 'legacy', 'inteltlv': 'tlv', 'intelunshipped': 'unshipped', 'intelslow': 'slow', 'intelretry': 'retry', 'intelwsp': 'wsp', 'intelhogstall': 'legacy'}
SLOW_EVENT_DELAY_S = 0.005
HCI_VERSION = 9
MANUFACTURER = 0x0002
EIR_LEN = 240


def addr_bytes(text):
    return bytes(int(x, 16) for x in text.split(':'))[::-1]


def cod_bytes(cod):
    return struct.pack('<I', cod)[:3]


def event(code, params):
    return bytes([code, len(params)]) + params


class BtModel:
    def __init__(self, log, mode='normal', addr='00:1A:7D:DA:71:13', fw=''):
        self.log = log
        self.mode = mode
        self.addr = addr_bytes(addr)
        self.events = []
        self.bulk_events = []
        self.cmds = []
        self.violations = 0
        self.inquiry_modes = []
        self.scanning = False
        self.event_mask = 0
        self.le_scanning = False
        self.le_params = []
        self.le_enables = []
        self.conns = []
        self.handle = 0x0041
        self.peri = None
        self.intel = None
        self.acl_count = 0
        self.event_delay = SLOW_EVENT_DELAY_S if mode == 'intelslow' else 0.0
        self.event_ready_at = 0.0
        if mode in INTEL_MODES:
            from btintel import IntelBoot
            self.intel = IntelBoot(self, fw, INTEL_MODES[mode])
        # intelhogstall: the Surface AX201 case (r1733), bulk IN stalls after the firmware boot until CLEAR_FEATURE(HALT).
        self.bulk_in_halted = False
        if mode in ('hog', 'hogreject', 'intelhogstall'):
            from btperi import BtPeri
            self.peri = BtPeri(log, self.addr, mode == 'hogreject')

    def complete(self, op, ret):
        queue = self.bulk_events if self.intel is not None and op == OP_INTEL_SECURE_SEND else self.events
        queue.append(event(EV_COMMAND_COMPLETE, bytes([1]) + struct.pack('<H', op) + ret))
        self.event_ready_at = time.monotonic() + self.event_delay

    def status(self, op, status):
        self.events.append(event(EV_COMMAND_STATUS, bytes([status, 1]) + struct.pack('<H', op)))

    def rows(self):
        a1 = addr_bytes('AA:BB:CC:00:00:01')
        a2 = addr_bytes('11:22:33:44:55:66')
        a3 = addr_bytes('DE:AD:BE:EF:00:07')
        e1 = a1 + bytes([1, 0]) + cod_bytes(0x240404) + struct.pack('<H', 0x1234) + bytes([(-45) & 255])
        self.events.append(event(EV_INQUIRY_RSSI, bytes([1]) + e1))
        e2 = a2 + bytes([1, 0, 0]) + cod_bytes(0x5A020C) + struct.pack('<H', 0x2345)
        self.events.append(event(EV_INQUIRY_RESULT, bytes([1]) + e2))
        name = b'Test Laptop'
        eir = (bytes([len(name) + 1, 0x09]) + name).ljust(EIR_LEN, b'\0')
        e3 = a3 + bytes([1, 0]) + cod_bytes(0x000104) + struct.pack('<H', 0x3456) + bytes([(-60) & 255])
        self.events.append(event(EV_EXTENDED, bytes([1]) + e3 + eir))
        e1b = a1 + bytes([1, 0]) + cod_bytes(0x240404) + struct.pack('<H', 0x1234) + bytes([(-40) & 255])
        self.events.append(event(EV_INQUIRY_RSSI, bytes([1]) + e1b))
        self.events.append(event(EV_INQUIRY_COMPLETE, bytes([0])))

    def le_event(self, reports):
        n = len(reports)
        body = bytes([2, n])
        body += bytes(r[0] for r in reports)
        body += bytes(r[1] for r in reports)
        body += b''.join(addr_bytes(r[2]) for r in reports)
        body += bytes(len(r[3]) for r in reports)
        body += b''.join(r[3] for r in reports)
        body += bytes(r[4] & 255 for r in reports)
        if self.event_mask >> LE_MASK_BIT & 1:
            self.events.append(event(EV_LE_META, body))
        else:
            self.violations += 1
            self.log('bt: LE meta event withheld, event mask lacks bit %d' % LE_MASK_BIT)

    def crowd_rows(self):
        # Phones in a crowd: nameless random advertisers first, then a HID mouse whose name arrives in the scan response.
        flags = bytes([2, 1, 6])
        for i in range(CROWD_SIZE):
            self.le_event([(0, 1, '5A:00:00:00:00:%02X' % i, flags, -80)])
        mouse = flags + bytes([3, 3, 0x12, 0x18]) + bytes([3, 0x19, 0xC2, 0x03])
        self.le_event([(0, 1, 'C0:AA:BB:CC:DD:EE', mouse, -61)])
        self.le_event([(4, 1, 'C0:AA:BB:CC:DD:EE', bytes([11, 0x09]) + b'Test Mouse', -61)])

    def le_rows(self):
        if self.mode == 'lecrowd':
            self.crowd_rows()
            return
        kbd = bytes([2, 1, 6, 3, 3, 0x12, 0x18]) + bytes([13, 0x09]) + b'BLE Keyboard'
        self.le_event([(0, 1, 'C0:11:22:33:44:55', kbd, -50)])
        flags = bytes([2, 1, 6])
        thermo = bytes([7, 0x09]) + b'Thermo'
        self.le_event([(0, 0, 'F1:00:00:00:00:01', flags, -70), (0, 0, 'F2:00:00:00:00:02', thermo, -80)])
        self.le_event([(4, 0, 'F1:00:00:00:00:01', bytes([7, 0x09]) + b'Tag F1', -68)])
        self.le_event([(0, 1, 'C0:11:22:33:44:55', kbd, -42)])

    def firmware_booted(self):
        if self.mode == 'intelhogstall':
            self.bulk_in_halted = True
            self.log('bt: bulk-in halted after the firmware boot')

    def control(self, rt, req, val, idx, data, ln):
        if rt == USB_RT_ENDPOINT_OUT and req == USB_REQ_CLEAR_FEATURE and val == USB_FEATURE_HALT and idx & 0x80:
            if self.bulk_in_halted:
                self.log('bt: bulk-in halt cleared')
            self.bulk_in_halted = False
            return b''
        if rt != 0x20 or req != 0:
            return None
        if len(data) < 3 or len(data) != 3 + data[2]:
            self.violations += 1
            self.log('bt: malformed command length %d' % len(data))
            return None
        op = struct.unpack_from('<H', data)[0]
        params = data[3:]
        self.cmds.append(op)
        self.log('bt: command %04x params=%s' % (op, params.hex()))
        if self.intel is not None and self.intel.takes(op):
            self.intel.command(op, params, False)
            return b''
        if op == OP_RESET:
            if self.mode == 'badstatus':
                self.complete(op, bytes([0x01]))
            elif self.mode != 'noreply':
                self.complete(op, bytes([0]))
        elif op == OP_VERSION:
            self.complete(op, bytes([0, HCI_VERSION]) + struct.pack('<HBHH', 0x0100, 9, MANUFACTURER, 0x0200))
        elif op == OP_ADDR:
            self.complete(op, bytes([0]) + self.addr)
        elif op == OP_SET_EVENT_MASK:
            if len(params) != 8:
                self.violations += 1
            else:
                self.event_mask = struct.unpack('<Q', params)[0]
            self.complete(op, bytes([0]))
        elif op == OP_LE_SCAN_PARAMS:
            self.le_params.append(params)
            if len(params) != 7:
                self.violations += 1
            self.complete(op, bytes([0]))
        elif op == OP_LE_SCAN_ENABLE:
            if len(params) != 2:
                self.violations += 1
                self.complete(op, bytes([0x12]))
            elif self.mode == 'lefail':
                self.complete(op, bytes([0x0C]))
            else:
                self.le_enables.append(params[0])
                self.le_scanning = params[0] == 1
                self.complete(op, bytes([0]))
                if self.le_scanning:
                    self.le_rows()
        elif op == OP_LE_CREATE_CONN:
            if len(params) != 25 or self.le_scanning:
                self.violations += 1
                self.status(op, 0x0C)
            else:
                self.status(op, 0)
                peer = params[6:12]
                if self.mode == 'connfail':
                    status = 0x3E
                else:
                    status = 0
                    self.conns.append((self.handle, peer.hex()))
                    if self.peri:
                        self.peri.connected(self.handle, peer, params[5])
                body = bytes([1, status]) + struct.pack('<H', self.handle) + bytes([0, params[5]]) + peer + struct.pack('<HHH', 0x18, 0, 0x48) + bytes([0])
                self.events.append(event(EV_LE_META, body))
        elif op == OP_LE_CREATE_CONN_CANCEL:
            self.complete(op, bytes([0]))
        elif op == OP_DISCONNECT:
            if len(params) != 3 or not self.conns or struct.unpack_from('<H', params)[0] != self.conns[-1][0]:
                self.violations += 1
                self.status(op, 0x02)
            else:
                self.status(op, 0)
                self.conns.pop()
                self.events.append(event(EV_DISCONNECT_COMPLETE, bytes([0]) + struct.pack('<H', self.handle) + bytes([0x16])))
        elif op == OP_LE_START_ENC:
            self.start_encryption(op, params)
        elif op == OP_INQUIRY_MODE:
            self.inquiry_modes.append(params[0] if params else 0xFF)
            self.complete(op, bytes([0]))
        elif op == OP_INQUIRY:
            if self.mode == 'noinquiry' or len(params) != 5:
                self.status(op, 0x0C)
            else:
                self.scanning = True
                self.status(op, 0)
                self.rows()
        elif op == OP_INQUIRY_CANCEL:
            self.scanning = False
            self.complete(op, bytes([0]))
        else:
            self.violations += 1
            self.complete(op, bytes([0x01]))
        return b''

    def start_encryption(self, op, params):
        if len(params) != 28 or not self.peri or not self.conns:
            self.violations += 1
            self.status(op, 0x0C)
            return
        handle = struct.unpack_from('<H', params)[0]
        how = self.peri.encryption_request(bytes(params[12:28]), bytes(params[2:10]), struct.unpack_from('<H', params, 10)[0])
        self.status(op, 0)
        if how is None:
            self.log('bt: encryption refused, key mismatch')
            self.events.append(event(EV_ENC_CHANGE, bytes([0x06]) + struct.pack('<HB', handle, 0)))
            return
        self.log('bt: encryption on via %s' % how)
        self.events.append(event(EV_ENC_CHANGE, bytes([0]) + struct.pack('<HB', handle, 1)))
        self.peri.encryption_on(how)

    def acl_out(self, data):
        if self.intel is not None and self.intel.bulk(data):
            return
        self.acl_count += 1
        if not self.peri:
            self.log('bt: acl out ignored (%d octets)' % len(data))
            return
        self.peri.acl_in(data)
        self.events.append(event(EV_COMPLETED, bytes([1]) + struct.pack('<HH', self.handle, 1)))

    def acl_ready(self):
        if not self.peri:
            return []
        return self.peri.ready_packets()

    def bulk_event(self):
        if not self.bulk_events or time.monotonic() < self.event_ready_at:
            return None
        return self.bulk_events.pop(0)

    def packets(self, mps):
        if not self.events or time.monotonic() < self.event_ready_at:
            return []
        ev = self.events.pop(0)
        chunks = [ev[i:i + mps] for i in range(0, len(ev), mps)]
        if len(ev) % mps == 0:
            chunks.append(b'')
        return chunks
