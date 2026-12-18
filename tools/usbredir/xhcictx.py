# SPDX-License-Identifier: GPL-2.0-only
# Reads the isochronous IN endpoint contexts the guest announced to the emulated xHCI, through the QEMU human monitor
# (`info pci`, `xp`). QEMU's xHCI does not check packet sizes against the endpoint context, real controllers do
# (a mismatch is a Transaction Error), so the camera model compares the context itself (uvcmodel.UvcModel.check_context).
import re
import socket
import time

PROMPT = b'(qemu) '
XHCI_PCI_ID = '1b36:000d'
CAP_HCSPARAMS1 = 0x04
CAP_HCCPARAMS1 = 0x10
OP_DCBAAP = 0x30
CSZ_BIT = 1 << 2
POINTER_MASK = ~0x3F
EP_TYPE_ISOC_IN = 5
EP_STATE_DISABLED = 0
CTX_SIZE_32 = 32
CTX_SIZE_64 = 64
READ_TIMEOUT_S = 5.0


class Monitor:
    def __init__(self, path):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.settimeout(READ_TIMEOUT_S)
        self.sock.connect(path)
        self.read_until_prompt()

    def read_until_prompt(self):
        buf = b''
        deadline = time.time() + READ_TIMEOUT_S
        while not buf.endswith(PROMPT):
            if time.time() > deadline:
                raise TimeoutError('monitor prompt missing')
            buf += self.sock.recv(65536)
        return buf.decode('latin-1')

    def command(self, text):
        self.sock.sendall(text.encode() + b'\n')
        return self.read_until_prompt()

    def close(self):
        self.sock.close()


def parse_words(reply):
    # `xp /Nwx addr` prints "<addr>: 0x<w> 0x<w> ..." per line
    words = []
    for line in reply.splitlines():
        if ':' in line:
            words += [int(w, 16) for w in re.findall(r'0x([0-9a-fA-F]+)', line.split(':', 1)[1])]
    return words


def read_words(mon, addr, count):
    words = parse_words(mon.command('xp /%dwx 0x%x' % (count, addr)))
    if len(words) < count:
        raise ValueError('xp 0x%x: %d of %d words' % (addr, len(words), count))
    return words[:count]


def read_u64(mon, addr):
    lo, hi = read_words(mon, addr, 2)
    return (hi << 32) | lo


def xhci_bars(mon):
    # BAR0 of every xHCI the guest sees
    bars = []
    for block in re.split(r'\n\s*Bus ', mon.command('info pci')):
        if XHCI_PCI_ID not in block:
            continue
        m = re.search(r'BAR0: \d+ bit memory at 0x([0-9a-fA-F]+)', block)
        if m:
            bars.append(int(m.group(1), 16))
    return bars


def isoc_in_contexts(mon, bar):
    # (slot, dci, max packet size, max burst) of every enabled isochronous IN endpoint of one controller
    caplen = read_words(mon, bar, 1)[0] & 0xFF
    max_slots = read_words(mon, bar + CAP_HCSPARAMS1, 1)[0] & 0xFF
    ctx_size = CTX_SIZE_64 if read_words(mon, bar + CAP_HCCPARAMS1, 1)[0] & CSZ_BIT else CTX_SIZE_32
    dcbaa = read_u64(mon, bar + caplen + OP_DCBAAP) & POINTER_MASK
    found = []
    for slot in range(1, max_slots + 1):
        out_ctx = read_u64(mon, dcbaa + slot * 8) & POINTER_MASK
        if out_ctx == 0:
            continue
        # output device context: slot context, then endpoint contexts by DCI
        for dci in range(2, 32):
            dw0, dw1 = read_words(mon, out_ctx + dci * ctx_size, 2)
            ep_type = (dw1 >> 3) & 7
            if ep_type == EP_TYPE_ISOC_IN and (dw0 & 7) != EP_STATE_DISABLED:
                found.append((slot, dci, dw1 >> 16, (dw1 >> 8) & 0xFF))
    return found


def all_isoc_in_contexts(monitor_path):
    mon = Monitor(monitor_path)
    try:
        out = []
        for bar in xhci_bars(mon):
            out += isoc_in_contexts(mon, bar)
        return out
    finally:
        mon.close()
