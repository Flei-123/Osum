import struct

OP_VERSION = 0xFC05
OP_SECURE_SEND = 0xFC09
OP_INTEL_RESET = 0xFC01
OP_WRITE_BOOT_PARAMS = 0xFC0E
OP_READ_BOOT_PARAMS = 0xFC0D
EV_VENDOR = 0xFF
SUB_BOOTUP = 0x02
SUB_LOADED = 0x06

HEADER_LEN = 644
CSS_LEN = 128
PKEY_LEN = 256
SIG_OFF = 388
SIG_LEN = 256
CHUNK_MAX = 252
SEND_CSS = 0
SEND_DATA = 1
SEND_SIG = 2
SEND_PKEY = 3

LEGACY_PLATFORM = 0x37
LEGACY_VARIANT = 0x13
LEGACY_HW_REVISION = 0x20
UNSHIPPED_VARIANT = 0x14
UNSHIPPED_HW_REVISION = 9
LEGACY_FW_REVISION = 1
SLOW_FW_REVISION = 2
FW_BOOTLOADER = 0x06
# Intel 8265 (WsP) as seen on the HP EliteBook (build 7999): words 0x06120C37 0x0F261A00, image ibt-12-<dev_revid>.sfi.
WSP_VARIANT = 0x0C
WSP_HW_REVISION = 0x12
WSP_FW_REVISION = 0
WSP_BUILD = bytes([0x1A, 0x26, 0x0F, 0])
WSP_DEV_REVID = 16
BOOT_PARAMS_LEN = 22
FW_OPERATIONAL = 0x23

TLV_CNVI_TOP = 0x10
TLV_CNVR_TOP = 0x11
TLV_IMAGE_TYPE = 0x1C
TLV_SECURE_BOOT = 0x28
TLV_CNVI_VALUE = 0x01000900
TLV_CNVR_VALUE = 0x02000910
IMG_BOOTLOADER = 1
IMG_OPERATIONAL = 3


def tlv(ident, value, size):
    return bytes([ident, size]) + value.to_bytes(size, 'little')


def boot_param_of(fw):
    at = HEADER_LEN
    while at + 3 <= len(fw):
        op, plen = struct.unpack_from('<HB', fw, at)
        if op == OP_WRITE_BOOT_PARAMS and plen >= 4:
            return struct.unpack_from('<I', fw, at + 3)[0]
        at += 3 + plen
    return None


class IntelBoot:
    def __init__(self, bt, fw_path, kind):
        self.bt = bt
        self.tlv_format = kind == 'tlv'
        self.variant = UNSHIPPED_VARIANT if kind == 'unshipped' else LEGACY_VARIANT
        self.hw_revision = UNSHIPPED_HW_REVISION if kind == 'unshipped' else LEGACY_HW_REVISION
        self.wsp = kind == 'wsp'
        self.boot_params_read = False
        if self.wsp:
            self.variant, self.hw_revision = WSP_VARIANT, WSP_HW_REVISION
        self.fw = open(fw_path, 'rb').read() if fw_path else b''
        self.boot_param = boot_param_of(self.fw)
        self.fw_revision = SLOW_FW_REVISION if kind == 'slow' else LEGACY_FW_REVISION
        if self.wsp:
            self.fw_revision = WSP_FW_REVISION
        self.operational = False
        self.regions = self.empty_regions()
        self.reject_first_download = kind == 'retry'
        self.loaded = False
        self.bulk_sends = 0
        self.control_sends = 0

    @staticmethod
    def empty_regions():
        return {SEND_CSS: bytearray(), SEND_PKEY: bytearray(), SEND_SIG: bytearray(), SEND_DATA: bytearray()}

    def flaw(self, text):
        self.bt.violations += 1
        self.bt.log('btintel: ' + text)

    def takes(self, op):
        return op in (OP_VERSION, OP_SECURE_SEND, OP_INTEL_RESET) or not self.operational

    def version_payload(self):
        if self.tlv_format:
            image = IMG_OPERATIONAL if self.operational else IMG_BOOTLOADER
            return (bytes([0]) + tlv(TLV_CNVI_TOP, TLV_CNVI_VALUE, 4) + tlv(TLV_CNVR_TOP, TLV_CNVR_VALUE, 4)
                    + tlv(TLV_IMAGE_TYPE, image, 1) + tlv(TLV_SECURE_BOOT, 1, 1))
        variant = FW_OPERATIONAL if self.operational else FW_BOOTLOADER
        build = WSP_BUILD if self.wsp else bytes(4)
        return bytes([0, LEGACY_PLATFORM, self.variant, self.hw_revision, variant, self.fw_revision]) + build

    def boot_params(self):
        self.boot_params_read = True
        self.bt.log('btintel: read boot params dev_revid=%d' % WSP_DEV_REVID)
        params = bytearray(BOOT_PARAMS_LEN)
        struct.pack_into('<H', params, 3, WSP_DEV_REVID)
        params[5] = 1
        self.bt.complete(OP_READ_BOOT_PARAMS, bytes([0]) + bytes(params))

    def command(self, op, params, bulk):
        if op == OP_VERSION:
            self.bt.log('btintel: read version operational=%d' % int(self.operational))
            self.bt.complete(op, self.version_payload())
        elif op == OP_READ_BOOT_PARAMS and not self.operational:
            self.boot_params()
        elif op == OP_SECURE_SEND:
            self.secure_send(params, bulk)
        elif op == OP_INTEL_RESET:
            self.reset(params)
        else:
            self.flaw('command %04x while in bootloader' % op)
            self.bt.complete(op, bytes([1]))

    def bulk(self, data):
        if self.operational or len(data) < 3 or struct.unpack_from('<H', data)[0] != OP_SECURE_SEND:
            return False
        if len(data) != 3 + data[2]:
            self.flaw('malformed bulk command length %d' % len(data))
            return True
        self.command(OP_SECURE_SEND, data[3:], True)
        return True

    def secure_send(self, params, bulk):
        if self.operational:
            self.flaw('secure send after boot')
            self.bt.complete(OP_SECURE_SEND, bytes([1]))
            return
        if not bulk:
            self.control_sends += 1
            self.flaw('secure send arrived on the control pipe, a real controller ignores it')
            return
        self.bulk_sends += 1
        kind = params[0] if params else 0xFF
        if kind not in self.regions or len(params) < 2 or len(params) - 1 > CHUNK_MAX:
            self.flaw('bad secure send fragment type %d length %d' % (kind, len(params)))
            self.bt.complete(OP_SECURE_SEND, bytes([0x12]))
            return
        if kind == SEND_CSS:
            if self.wsp and not self.boot_params_read:
                self.flaw('download started without read boot params, the image name needs dev_revid')
            self.regions = self.empty_regions()
            if self.reject_first_download:
                self.reject_first_download = False
                self.bt.log('btintel: rejecting the first download attempt')
                self.bt.complete(OP_SECURE_SEND, bytes([0x12]))
                return
        self.regions[kind] += params[1:]
        self.bt.complete(OP_SECURE_SEND, bytes([0]))
        if self.complete_download():
            self.bt.events.append(bytes([EV_VENDOR, 2, SUB_LOADED, 0]))

    def complete_download(self):
        if self.loaded or len(self.regions[SEND_DATA]) != len(self.fw) - HEADER_LEN:
            return False
        checks = (
            (SEND_CSS, self.fw[:CSS_LEN]),
            (SEND_PKEY, self.fw[CSS_LEN:CSS_LEN + PKEY_LEN]),
            (SEND_SIG, self.fw[SIG_OFF:SIG_OFF + SIG_LEN]),
            (SEND_DATA, self.fw[HEADER_LEN:]),
        )
        for kind, want in checks:
            if bytes(self.regions[kind]) != want:
                self.flaw('region %d differs from the firmware file' % kind)
        self.loaded = True
        self.bt.log('btintel: firmware download complete bulk=%d' % self.bulk_sends)
        return True

    def reset(self, params):
        if self.operational or not self.loaded or len(params) != 8:
            self.flaw('reset outside a finished download')
            self.bt.complete(OP_INTEL_RESET, bytes([1]))
            return
        boot = struct.unpack_from('<I', params, 4)[0]
        if params[:4] != bytes([0, 1, 0, 1]) or boot != self.boot_param:
            self.flaw('reset parameters %s do not match the firmware' % params.hex())
        self.operational = True
        self.bt.log('btintel: reset to operational boot=%08x' % boot)
        self.bt.firmware_booted()
        self.bt.events.append(bytes([EV_VENDOR, 13, SUB_BOOTUP]) + bytes(12))
