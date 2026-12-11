#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Independent Python model of lib/ipts (heatmap decode, contact detection, finger tracking).

Written from the spec in lib/ipts/README.md, not from the Firn code: plain lists and integer math, so
the answer lines it formats must equal the oracle's byte for byte."""
import struct

MAX_ROWS, MAX_COLS = 64, 96
ACTIVATION, DEACTIVATION, MERGE_DEPTH = 24, 20, 20
MIN_AREA, PALM_AREA, PALM_SPAN = 2, 36, 8
MAX_PEAKS, MAX_CANDIDATES = 32, 16
MAX_SLOTS, LIFT_GRACE = 10, 1
MATCH_DIST, PALM_ZONE = 3 * 256, 8 * 256
TIP, PALM, PRESSURE_SHIFT = 1, 64, 16
FREE, ACTIVE, LIFTED = 0, 1, 2


# ---- report encoding (iptsd ipts/protocol) ---------------------------------------------------------
def hid_frame(ftype, payload):
    return struct.pack("<IBBB", 7 + len(payload), 0, ftype, 0) + payload


def rep_frame(rtype, payload):
    return struct.pack("<BBH", rtype, 0, len(payload)) + payload


def dims_report(rows, cols, zmin=0, zmax=255):
    return rep_frame(0x03, bytes([rows, cols, 0, rows - 1, 0, cols - 1, zmin, zmax]))


def touch_report(items, nested=True, rid=7, ts=0x100):
    body = hid_frame(0xFF, b"".join(items))
    return bytes([rid]) + struct.pack("<H", ts) + (hid_frame(0x00, body) if nested else body)


def grid_report(sig, rows, cols, zmin=0, zmax=255, with_dims=True):
    raw = bytes(zmax - v * (zmax - zmin) // 255 if zmax > zmin else zmax for v in sig)
    items = ([dims_report(rows, cols, zmin, zmax)] if with_dims else []) + [rep_frame(0x25, raw)]
    return touch_report(items)


def metadata_report(rows, cols, xx=1.0, yy=1.0, header=True):
    dims = struct.pack("<IIII", rows, cols, 28000, 19000)
    transform = struct.pack("<ffffff", xx, 0.0, 0.0, 0.0, yy, 0.0)
    frame = dims + b"\x01" + transform + bytes(64)
    return (b"\x0a" if header else b"") + hid_frame(0x02, frame)


# ---- heatmap decode ---------------------------------------------------------------------------------
class Heat:
    def __init__(self):
        self.rows = self.cols = 0
        self.zmin, self.zmax = 0, 255
        self.meta = None
        self.inv = (False, False)
        self.heatmaps = self.rejected = 0

    def walk(self, buf, off, end, depth, items):
        if depth > 4:
            return
        while off + 7 <= end:
            size = struct.unpack_from("<I", buf, off)[0]
            if size < 7 or off + size > end:
                return
            ftype = buf[off + 5]
            if ftype == 0:
                self.walk(buf, off + 7, off + size, depth + 1, items)
            elif ftype == 0xFF:
                p = off + 7
                while p + 4 <= off + size:
                    n = struct.unpack_from("<H", buf, p + 2)[0]
                    if p + 4 + n > off + size:
                        break
                    if len(items) < 16:
                        items.append((buf[p], bytes(buf[p + 4:p + 4 + n])))
                    p += 4 + n
            elif ftype in (1, 2) and len(items) < 16:
                items.append((0x100 | ftype, bytes(buf[off + 7:off + size])))
            off += size

    def items(self, buf, header):
        out = []
        if len(buf) >= header + 7:
            self.walk(buf, header, len(buf), 0, out)
        return out

    def load(self, data):
        if self.rows == 0 or self.cols == 0:
            if not self.meta:
                self.rejected += 1
                return None
            self.rows, self.cols = self.meta
        cells = self.rows * self.cols
        if self.rows > MAX_ROWS or self.cols > MAX_COLS or cells == 0 or len(data) < cells:
            self.rejected += 1
            return None
        lo, hi = self.zmin, self.zmax
        span = hi - lo if hi > lo else 1
        out = []
        for raw in data[:cells]:
            v = hi - min(max(raw, lo), hi)
            out.append(v if span == 255 else v * 255 // span)
        self.heatmaps += 1
        return out

    def ingest(self, buf):
        grid = None
        for kind, p in self.items(buf, 3):
            if kind == 0x03 and len(p) >= 8:
                self.rows, self.cols, self.zmin, self.zmax = p[0], p[1], p[6], p[7] or 255
            if kind == 0x25:
                grid = self.load(p) or grid
            if kind == 0x101:
                if len(p) < 9:
                    self.rejected += 1
                    continue
                size = min(struct.unpack_from("<I", p, 5)[0], len(p) - 9)
                grid = self.load(p[9:9 + size]) or grid
        return grid

    def set_metadata(self, buf):
        for header in (1, 0):
            for kind, p in self.items(buf, header):
                if kind == 0x102 and len(p) >= 105:
                    rows, cols = struct.unpack_from("<II", p, 0)
                    xx, yy = struct.unpack_from("<I", p, 17)[0], struct.unpack_from("<I", p, 33)[0]
                    neg = lambda b: bool(b & 0x80000000) and bool(b & 0x7FFFFFFF)
                    self.inv = (neg(xx), neg(yy))
                    ok = 0 < rows <= MAX_ROWS and 0 < cols <= MAX_COLS
                    self.meta = (rows, cols) if ok else None
                    return ok
        return False

    def geometry(self):
        return f" rows={self.rows} cols={self.cols} zmin={self.zmin} zmax={self.zmax} hm={self.heatmaps} rej={self.rejected}"


def fnv(grid):
    h = 0xCBF29CE484222325
    for v in grid:
        h = ((h ^ v) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return h


# ---- contact detection ------------------------------------------------------------------------------
def neighbours(c, rows, cols):
    r, k = divmod(c, cols)
    for dr in (-1, 0, 1):
        for dc in (-1, 0, 1):
            if (dr or dc) and 0 <= r + dr < rows and 0 <= k + dc < cols:
                yield (r + dr) * cols + k + dc


def detect(sig, rows, cols):
    counts = [0] * 256
    for v in sig:
        counts[v] += 1
    neutral = counts.index(max(counts))
    deact, act = neutral + DEACTIVATION, neutral + ACTIVATION
    up = {}
    label = [0xFF] * len(sig)
    peaks = []
    for c, v in enumerate(sig):
        if v < deact:
            continue
        best = c
        for n in neighbours(c, rows, cols):
            if sig[n] > sig[best] or (sig[n] == sig[best] and n < best):
                best = n
        up[c] = best
        if best == c and v >= act and len(peaks) < MAX_PEAKS:
            label[c] = len(peaks)
            peaks.append(c)
    for c in up:
        if up[c] != c:
            root = c
            while up[root] != root:
                root = up[root]
            label[c] = label[root]
    count = len(peaks)
    saddle = [[0] * count for _ in range(count)]
    for c in range(len(sig)):
        r, k = divmod(c, cols)
        for n in ((c + 1) if k + 1 < cols else None, (c + cols) if r + 1 < rows else None,
                  (c + cols - 1) if r + 1 < rows and k > 0 else None,
                  (c + cols + 1) if r + 1 < rows and k + 1 < cols else None):
            if n is None or label[c] == 0xFF or label[n] == 0xFF or label[c] == label[n]:
                continue
            s = min(sig[c], sig[n])
            a, b = label[c], label[n]
            saddle[a][b] = saddle[b][a] = max(saddle[a][b], s)
    parent = list(range(count))
    peak = [sig[p] for p in peaks]

    def find(a):
        while parent[a] != a:
            a = parent[a]
        return a

    changed = True
    while changed:
        changed = False
        for a in range(count):
            for b in range(a + 1, count):
                s, ra, rb = saddle[a][b], find(a), find(b)
                if s == 0 or ra == rb or min(peak[ra], peak[rb]) > s + MERGE_DEPTH:
                    continue
                win, lose = (rb, ra) if peak[rb] > peak[ra] or (peak[rb] == peak[ra] and rb < ra) else (ra, rb)
                parent[lose] = win
                peak[win] = max(peak[win], peak[lose])
                changed = True
    groups = {g: dict(area=0, sw=0, swx=0, swy=0, c0=1 << 16, c1=0, r0=1 << 16, r1=0) for g in range(count)}
    for c, lab in enumerate(label):
        if lab == 0xFF:
            continue
        g, w = groups[find(lab)], sig[c] - deact + 1
        r, k = divmod(c, cols)
        g["area"] += 1
        g["sw"] += w
        g["swx"] += w * k
        g["swy"] += w * r
        g["c0"], g["c1"] = min(g["c0"], k), max(g["c1"], k)
        g["r0"], g["r1"] = min(g["r0"], r), max(g["r1"], r)
    found = []
    for gi in range(count):
        g = groups[gi]
        if parent[gi] != gi or g["area"] < MIN_AREA or len(found) >= MAX_CANDIDATES:
            continue
        span = max(g["c1"] - g["c0"] + 1, g["r1"] - g["r0"] + 1)
        found.append((g["swx"] * 256 // g["sw"], g["swy"] * 256 // g["sw"], g["area"], span, peak[gi],
                      int(g["area"] >= PALM_AREA or span >= PALM_SPAN)))
    return neutral, found


# ---- tracking ---------------------------------------------------------------------------------------
class Tracker:
    def __init__(self):
        self.state = [FREE] * MAX_SLOTS
        self.x = [0] * MAX_SLOTS
        self.y = [0] * MAX_SLOTS
        self.miss = [0] * MAX_SLOTS
        self.palm = [0] * MAX_SLOTS
        self.peak = [0] * MAX_SLOTS

    def take(self, s, cand):
        self.x[s], self.y[s], self.peak[s], self.miss[s] = cand[0], cand[1], cand[4], 0
        if cand[5]:
            self.palm[s] = 1

    @staticmethod
    def d2(ax, ay, bx, by):
        return (ax - bx) ** 2 + (ay - by) ** 2

    def near_palm(self, x, y):
        return any(self.state[s] == ACTIVE and self.palm[s] and self.d2(self.x[s], self.y[s], x, y) <= PALM_ZONE ** 2
                   for s in range(MAX_SLOTS))

    def update(self, cands, rows, cols, inv):
        self.state = [FREE if st == LIFTED else st for st in self.state]
        owner = [None] * len(cands)
        taken = set()
        while True:
            best, best_d = None, MATCH_DIST ** 2 + 1
            for s in range(MAX_SLOTS):
                if self.state[s] != ACTIVE or s in taken:
                    continue
                for k, cand in enumerate(cands):
                    d = self.d2(self.x[s], self.y[s], cand[0], cand[1])
                    if owner[k] is None and d < best_d:
                        best, best_d = (s, k), d
            if best is None:
                break
            taken.add(best[0])
            owner[best[1]] = best[0]
            self.take(best[0], cands[best[1]])
        for s in range(MAX_SLOTS):
            if self.state[s] == ACTIVE and s not in owner:
                self.miss[s] += 1
                if self.miss[s] > LIFT_GRACE:
                    self.state[s] = LIFTED
        for k, cand in enumerate(cands):
            free = next((s for s in range(MAX_SLOTS) if self.state[s] == FREE), None)
            if owner[k] is None and free is not None:
                self.state[free], self.palm[free] = ACTIVE, 0
                self.take(free, cand)
                if self.near_palm(self.x[free], self.y[free]):
                    self.palm[free] = 1
        return [self.record(s, rows, cols, inv) for s in range(MAX_SLOTS) if self.state[s] != FREE]

    def record(self, s, rows, cols, inv):
        def scale(v, cells, flip):
            out = min(v * 0xFFFF // ((cells - 1) * 256), 0xFFFF) if cells > 1 else 0
            return 0xFFFF - out if flip else out
        flags = 0
        if self.state[s] == ACTIVE:
            flags = TIP | (min(self.peak[s] * 257, 0xFFFF) << PRESSURE_SHIFT) | (PALM if self.palm[s] else 0)
        return (s, scale(self.x[s], cols, inv[0]), scale(self.y[s], rows, inv[1]), flags)


def frame_line(heat, tracker, buf):
    """The oracle's `F` answer for one report."""
    grid = heat.ingest(buf)
    if grid is None:
        return "F ready=0"
    neutral, found = detect(grid, heat.rows, heat.cols)
    records = tracker.update(found, heat.rows, heat.cols, heat.inv)
    return (f"F ready=1 neutral={neutral}" + "".join(" c=" + ",".join(map(str, c)) for c in found)
            + "".join(" r=" + ",".join(map(str, r)) for r in records))
