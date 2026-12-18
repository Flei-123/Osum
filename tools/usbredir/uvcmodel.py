# SPDX-License-Identifier: GPL-2.0-only
# USB Video Class camera model for tools/usbredir/usbdev.py: descriptors (YUY2 with two frame sizes, MJPEG with
# one, three isochronous alt settings), PROBE/COMMIT state machine, payload packets for the iso IN pipe.
# The stream runs as long as the host keeps the alt setting: frames follow each other back to back.
import struct

import xhcictx

WIDTH = 160
HEIGHT = 120
FRAME_BYTES = WIDTH * HEIGHT * 2
# (format index, frame index) -> (kind, width, height); kind 'yuy2' or 'mjpeg'
FRAMES = {(1, 1): ('yuy2', WIDTH, HEIGHT), (1, 2): ('yuy2', 80, 60), (2, 1): ('mjpeg', WIDTH, HEIGHT)}
MJPEG_BYTES = 3000
FRAME_INTERVAL = 333333
EP_ISO_IN = 0x81
VS_IF = 1
ALTS = (128, 512, 1024)
# HP-like camera (Chicony 05c8:080b): IAD, six alt settings. The usbredir harness did not boot the guest with the
# high-bandwidth settings of the real camera (wMaxPacketSize 0x0B20 / 0x1380); those are covered by the host gate
# (tools/uvc/run.sh). `hpbig` adds the extension units of the real camera (configuration above 512 bytes).
ALTS_HP = (0x0080, 0x0100, 0x0200, 0x0300, 0x0380, 0x0400)
# `hpfat` variant, like the real HP camera: frame 1 announces a 640x480 YUY2 frame buffer (so the largest setting is
# armed) and PROBE asks for more than any setting carries; the driver must fall back to the computed payload (r1376).
FAT_BUFFER_BYTES = 640 * 480 * 2
OVERASK_PAYLOAD = 3072
# `hpslow`: hpfat that answers SET_INTERFACE to a streaming alt late (the real HP bind failed ~409 ms after arming); longer than the
# kernel's 400 ms default control wait, shorter than the 5 s SET_INTERFACE wait.
SLOW_SETALT_S = 1.0
# extension units of the big variant: configuration 598 bytes, every alt setting behind the 512 byte USB descriptor buffer
EXT_UNITS_BIG = 13
PROBE_LEN = 26
# `uvc15`: a UVC 1.5 camera like the Surface Laptop 4 front camera (045e:0990) takes only its own 48 byte probe block
# and STALLs a 26 byte SET_CUR (bind why=4 on the device).
PROBE_LEN_15 = 48
BCD_UVC_10 = 0x0100
BCD_UVC_15 = 0x0150
# `surfacehb`: the Surface Laptop 4 camera as measured on the device (r1442): UVC 1.5, PROBE answers 2392 bytes, which the
# high-bandwidth setting 0x1350 (848 bytes x 3 transactions per microframe) carries; a larger setting (0x1400, 3 x 1024 bytes)
# exists, so the endpoint context built at configure time does not match the setting the stream selects.
ALTS_SURFACE_HB = (0x0080, 0x0200, 0x1350, 0x1400)
SURFACE_PAYLOAD = 2392
SURFACE_MODES = ('uvc15', 'surfacehb')
PACKET_GAP_SECS = 0.001
ISO_INTERVAL = 4
MAX_BURST = 40
HASH_SEED = 0xCBF29CE484222325
HASH_PRIME = 0x100000001B3
GUID_TAIL = bytes.fromhex('00001000800000aa00389b71')
GUID_YUY2 = b'YUY2' + GUID_TAIL
# IR sensor format (Chicony 05c8:0396): 8 bit grey, nothing the driver can hand out as YUYV or MJPEG
GUID_Y8 = b'Y800' + GUID_TAIL
SEL_PROBE = 0x01
SEL_COMMIT = 0x02
REQ_SET_CUR, REQ_GET_CUR, REQ_GET_MIN, REQ_GET_MAX, REQ_GET_DEF = 0x01, 0x81, 0x82, 0x83, 0x87


def effective_mps(wmax):
    # wMaxPacketSize bits 10..0 times the transactions per microframe of bits 12..11
    return (wmax & 0x7FF) * (1 + ((wmax >> 11) & 3))


def u16(x): return struct.pack('<H', x)
def u32(x): return struct.pack('<I', x)


def frame_bytes(fmt=1, frame=1):
    kind, w, h = FRAMES[(fmt, frame)]
    return MJPEG_BYTES if kind == 'mjpeg' else w * h * 2


def frame_pixels(fmt=1, frame=1):
    n = frame_bytes(fmt, frame)
    if FRAMES[(fmt, frame)][0] == 'mjpeg':
        # SOI .. EOI around filler; the driver only checks the markers
        return b'\xff\xd8' + bytes((i * 3 + 7) & 0xFF for i in range(n - 4)) + b'\xff\xd9'
    mul, add = (7, 3) if frame == 1 else (5, 1)
    return bytes((i * mul + add) & 0xFF for i in range(n))


def frame_hash(fmt=1, frame=1):
    h = HASH_SEED
    for b in frame_pixels(fmt, frame):
        h = ((h ^ b) * HASH_PRIME) & 0xFFFFFFFFFFFFFFFF
    return h


def frame_desc(index, w, h, nbytes):
    return (bytes([30, 0x24, 5, index, 0]) + u16(w) + u16(h) + u32(nbytes * 8 * 30) +
            u32(nbytes * 8 * 30) + u32(nbytes) + u32(FRAME_INTERVAL) + bytes([1]) + u32(FRAME_INTERVAL))


def ext_unit(unit_id):
    # vendor extension unit, 27 bytes (GUID, 4 controls, 1 input pin, 3 control bytes): the parser must skip what it does not know
    return bytes([27, 0x24, 6, unit_id]) + bytes(range(16)) + bytes([4, 1, 1, 3, 0, 0, 0])


def uvc_ifaces(hp=False, big=False, fat=False, bcd=BCD_UVC_10, alts=None, ir=False):
    vc = bytes([13, 0x24, 1]) + u16(bcd) + u16(13) + u32(48000000) + bytes([1, VS_IF])
    if big:
        vc += b''.join(ext_unit(4 + k) for k in range(EXT_UNITS_BIG))
        vc = vc[:5] + u16(len(vc)) + vc[7:]
    if ir:
        # one Y8 format with one frame and no MJPEG: no format the driver can stream
        fmt = bytes([27, 0x24, 4, 1, 1]) + GUID_Y8 + bytes([8, 1, 0, 0, 0, 0])
        body = fmt + frame_desc(1, WIDTH, HEIGHT, WIDTH * HEIGHT)
    else:
        fmt = bytes([27, 0x24, 4, 1, 2]) + GUID_YUY2 + bytes([16, 1, 0, 0, 0, 0])
        frm = frame_desc(1, WIDTH, HEIGHT, FAT_BUFFER_BYTES if fat else FRAME_BYTES) + frame_desc(2, 80, 60, frame_bytes(1, 2))
        mfmt = bytes([11, 0x24, 6, 2, 1, 1, 1, 0, 0, 0, 0])
        mfrm = bytearray(frame_desc(1, WIDTH, HEIGHT, MJPEG_BYTES))
        mfrm[2] = 7
        body = fmt + frm + mfmt + bytes(mfrm)
    hdr = bytes([14, 0x24, 1, 1 if ir else 2]) + u16(14 + len(body)) + bytes([EP_ISO_IN, 0, 3, 0, 0, 0, 1, 0])
    # IAD in front of the VC interface: one camera function made of two interfaces
    iad = bytes([8, 11, 0, 2, 0x0E, 3, 0, 0]) if hp else b''
    out = [dict(n=0, alt=0, cls=0x0E, sub=1, proto=0, extra=vc, eps=[], pre=iad),
           dict(n=VS_IF, alt=0, cls=0x0E, sub=2, proto=0, extra=hdr + body, eps=[])]
    for k, mps in enumerate(alts or (ALTS_HP if hp else ALTS)):
        out.append(dict(n=VS_IF, alt=k + 1, cls=0x0E, sub=2, proto=0, eps=[(EP_ISO_IN, 1, mps, ISO_INTERVAL)]))
    return out


class UvcModel:
    def __init__(self, log, mode, monitor=None):
        self.log = log
        self.mode = mode
        # QEMU monitor socket: when set, the endpoint context the guest built is compared at every stream start
        self.monitor = monitor
        self.context_ok = True
        self.violations = 0
        self.probed = None
        self.committed = None
        self.alt = 0
        self.streaming = False
        self.fid = 0
        self.pos = 0
        self.next_at = 0.0
        self.sent_packets = 0
        self.frames_sent = 0
        self.dropped = 0
        self.pixels = frame_pixels()
        self.want = (1, 1)
        self.alts = ALTS_HP if mode in ('hp', 'hpbig', 'hpfat', 'hpslow', 'uvc15') else ALTS
        if mode == 'surfacehb':
            self.alts = ALTS_SURFACE_HB
        self.probe_len = PROBE_LEN_15 if mode in SURFACE_MODES else PROBE_LEN

    def payload_size(self):
        if self.mode in ('bigpayload', 'hpfat', 'hpslow'):
            return OVERASK_PAYLOAD
        if self.mode == 'surfacehb':
            return SURFACE_PAYLOAD
        if self.mode == 'widen':
            return self.alts[-1]
        return self.alts[1]

    def probe_block(self, req):
        p = bytearray(self.probed or bytes(self.probe_len))
        p[0:2] = u16(1)
        p[2], p[3] = self.want
        p[4:8] = u32(FRAME_INTERVAL)
        p[18:22] = u32(frame_bytes(*self.want))
        p[22:26] = u32(self.payload_size())
        return bytes(p)

    def bad(self, why):
        self.violations += 1
        self.log('uvc violation: %s' % why)

    def control(self, rt, req, val, idx, data, ln):
        if rt not in (0x21, 0xA1) or (idx & 0xFF) != VS_IF:
            return None
        sel = val >> 8
        if sel not in (SEL_PROBE, SEL_COMMIT):
            return None
        if rt == 0x21 and req == REQ_SET_CUR:
            return self.set_cur(sel, data)
        if rt == 0xA1 and sel == SEL_PROBE and req in (REQ_GET_CUR, REQ_GET_MIN, REQ_GET_MAX, REQ_GET_DEF):
            return self.probe_block(req)[:ln]
        return None

    def set_cur(self, sel, data):
        if len(data) != self.probe_len:
            self.bad('SET_CUR length %d' % len(data))
            return None
        if sel == SEL_PROBE:
            if (data[2], data[3]) not in FRAMES:
                self.bad('probe asks format %d frame %d' % (data[2], data[3]))
            else:
                self.want = (data[2], data[3])
            self.probed = bytes(data)
            self.log('uvc probe fmt=%d frame=%d interval=%d' % (data[2], data[3], struct.unpack_from('<I', data, 4)[0]))
            return b''
        if self.probed is None:
            self.bad('commit without probe')
        if self.mode != 'nocommitcheck' and bytes(data[2:4]) != self.probe_block(REQ_GET_CUR)[2:4]:
            self.bad('commit differs from the device answer')
        self.committed = bytes(data)
        self.log('uvc commit payload=%d' % struct.unpack_from('<I', data, 22)[0])
        return b''

    def set_alt_delay(self, iface, alt):
        if self.mode == 'hpslow' and iface == VS_IF and alt:
            return SLOW_SETALT_S
        return 0.0

    def set_alt(self, iface, alt):
        if iface != VS_IF:
            return
        if alt and self.committed is None:
            self.bad('alt %d selected before commit' % alt)
        self.alt = alt
        if alt == 0:
            self.streaming = False

    def check_context(self):
        # A real xHCI polls the endpoint with the max packet size / burst of its context; a camera streaming another
        # setting answers with the wrong packet pattern (Transaction Error, Surface 045e:0990). QEMU does not check that.
        if self.monitor is None:
            return True
        wmax = self.alts[self.alt - 1] if 0 < self.alt <= len(self.alts) else 0
        want = (wmax & 0x7FF, (wmax >> 11) & 3)
        dci = (EP_ISO_IN & 0xF) * 2 + 1
        try:
            found = [(mps, burst) for (_slot, d, mps, burst) in xhcictx.all_isoc_in_contexts(self.monitor) if d == dci]
        except (OSError, ValueError) as err:
            self.bad('endpoint context unreadable: %s' % err)
            return False
        if want not in found:
            self.bad('endpoint context %s does not match alt %d (max packet %d, burst %d)' % (found, self.alt, want[0], want[1]))
            return False
        self.log('uvc endpoint context matches alt %d (max packet %d, burst %d)' % (self.alt, want[0], want[1]))
        return True

    def iso_start(self):
        self.context_ok = self.check_context()
        self.streaming = True
        self.fid = 0
        self.pos = 0
        self.pixels = frame_pixels(*self.want)
        self.next_at = 0.0
        self.log('uvc stream start alt=%d' % self.alt)

    def iso_stop(self):
        self.streaming = False
        self.log('uvc stream stop frames=%d packets=%d' % (self.frames_sent, self.sent_packets))

    def packet(self):
        mps = effective_mps(self.alts[self.alt - 1] if 0 < self.alt <= len(self.alts) else self.alts[0])
        if self.mode == 'surfacehb':
            mps = min(mps, SURFACE_PAYLOAD)
        room = mps - 2
        chunk = self.pixels[self.pos:self.pos + room]
        self.pos += len(chunk)
        eof = self.pos >= len(self.pixels)
        info = self.fid | (2 if eof else 0)
        if self.mode == 'errbit' and eof:
            info |= 0x40
        if eof:
            self.pos = 0
            self.fid ^= 1
            self.frames_sent += 1
        return bytes([2, info]) + chunk

    def next_packets(self, now):
        if not self.streaming or not self.context_ok:
            return []
        if self.next_at == 0.0:
            self.next_at = now
        out = []
        while self.next_at <= now and len(out) < MAX_BURST:
            self.next_at += PACKET_GAP_SECS
            pkt = self.packet()
            self.sent_packets += 1
            if self.mode == 'dropper' and self.sent_packets % 7 == 0:
                self.dropped += 1
                continue
            out.append((EP_ISO_IN, pkt))
        return out
