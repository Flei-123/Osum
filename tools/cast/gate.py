#!/usr/bin/env python3
import io, re, socket, statistics, sys, threading, time
from PIL import Image

BLOCK = 32
TOLERANCE_MEAN = 6.0
TOLERANCE_POINT = 40
GRID_COLS, GRID_ROWS = 8, 4
results = []


def check(ok, text):
    results.append(ok)
    print(("  OK    " if ok else "  FAIL  ") + text, flush=True)


def expected(frame, x, y, w, h):
    bx = (frame * 24) % (w - BLOCK)
    by = h // 2 - BLOCK // 2
    if bx <= x < bx + BLOCK and by <= y < by + BLOCK:
        return (255, 255, 255)
    return (x * 255 // (w - 1), y * 255 // (h - 1), (frame * 37) % 256)


def expected_image(frame, w, h):
    img = Image.new("RGB", (w, h))
    img.putdata([expected(frame, x, y, w, h) for y in range(h) for x in range(w)])
    return img


def mean_abs_diff(a, b):
    pa, pb = a.tobytes(), b.tobytes()
    return sum(abs(x - y) for x, y in zip(pa, pb)) / len(pa)


def read_parts(sock, limit, deadline):
    buf = b""
    parts = []
    sock.settimeout(1.0)
    while len(parts) < limit and time.time() < deadline:
        try:
            chunk = sock.recv(65536)
        except socket.timeout:
            continue
        if not chunk:
            break
        buf += chunk
        while True:
            m = re.search(rb"--orcastframe\r\n(.*?)\r\n\r\n", buf, re.S)
            if not m:
                break
            head = m.group(1).decode()
            length = int(re.search(r"Content-Length: (\d+)", head).group(1))
            start = m.end()
            if len(buf) < start + length:
                break
            seq = int(re.search(r"X-Cast-Frame: (\d+)", head).group(1))
            parts.append((time.time(), seq, buf[start:start + length]))
            buf = buf[start + length:]
    return parts


def http_get(port, path, timeout=20):
    s = socket.create_connection(("127.0.0.1", port), timeout=timeout)
    s.sendall(f"GET {path} HTTP/1.0\r\n\r\n".encode())
    data = b""
    try:
        while True:
            c = s.recv(65536)
            if not c:
                break
            data += c
    except socket.timeout:
        pass
    s.close()
    head, _, body = data.partition(b"\r\n\r\n")
    return head.decode(errors="replace"), body


def sender_checks(port, freeze_port, big_port, ready_deadline):
    while time.time() < ready_deadline:
        try:
            socket.create_connection(("127.0.0.1", port), timeout=2).close()
            break
        except OSError:
            time.sleep(1)
    parts = []
    while len(parts) < 10 and time.time() < ready_deadline:
        try:
            s = socket.create_connection(("127.0.0.1", port), timeout=20)
            s.sendall(b"GET /stream.mjpg HTTP/1.0\r\n\r\n")
            parts = read_parts(s, 12, time.time() + 20)
            s.close()
        except OSError:
            pass
        if len(parts) < 10:
            time.sleep(3)
    check(len(parts) >= 10, f"sender stream delivers frames ({len(parts)} in the window)")
    diffs = []
    for _, seq, jpg in parts:
        img = Image.open(io.BytesIO(jpg)).convert("RGB")
        diffs.append(mean_abs_diff(img, expected_image(seq, *img.size)))
    check(bool(diffs) and max(diffs) <= TOLERANCE_MEAN, f"pixels source vs received: mean abs diff max {max(diffs or [-1]):.2f} (tolerance {TOLERANCE_MEAN})")
    seqs = [p[1] for p in parts]
    check(bool(seqs) and seqs == list(range(seqs[0], seqs[0] + len(seqs))), f"frame numbers are consecutive ({seqs[:4]}...)")
    gaps = [(b[0] - a[0]) * 1000 for a, b in zip(parts, parts[1:])]
    med = statistics.median(gaps or [9999])
    print(f"  INFO  frame interval median {med:.0f} ms, max {max(gaps or [0]):.0f} ms at 10 fps target", flush=True)
    check(med < 250, f"frame interval median {med:.0f} ms < 250 ms")
    head, body = http_get(port, "/frame.jpg")
    check("image/jpeg" in head and Image.open(io.BytesIO(body)).size == (320, 200), "GET /frame.jpg returns a 320x200 JPEG")
    head, body = http_get(port, "/")
    check(b"stream.mjpg" in body and "text/html" in head, "GET / returns the viewer page")
    head, body = http_get(port, "/etc/passwd")
    check(head.startswith("HTTP/1.0 404"), "unknown path answers 404")
    s = socket.create_connection(("127.0.0.1", port), timeout=10)
    s.sendall(b"POST /stream.mjpg HTTP/1.0\r\n\r\n")
    check(s.recv(100).startswith(b"HTTP/1.0 404"), "POST is refused")
    s.close()
    s = socket.create_connection(("127.0.0.1", freeze_port), timeout=20)
    s.sendall(b"GET /stream.mjpg HTTP/1.0\r\n\r\n")
    parts = read_parts(s, 5, time.time() + 20)
    last = time.time()
    quiet = read_parts(s, 1, time.time() + 4)
    s.close()
    check(len(parts) == 5 and not quiet, "freeze counter-proof: stream stops after 5 frames and stays quiet for 4 s")
    stalled_ms = (time.time() - parts[-1][0]) * 1000 if parts else 0
    check(stalled_ms > 2000, f"client stall detector flags the frozen stream ({stalled_ms:.0f} ms without a frame > 2000)")
    s = socket.create_connection(("127.0.0.1", big_port), timeout=20)
    s.sendall(b"GET /stream.mjpg?w=960 HTTP/1.0\r\n\r\n")
    parts = read_parts(s, 4, time.time() + 40)
    s.close()
    sizes = {Image.open(io.BytesIO(p[2])).size for p in parts}
    check(len(parts) >= 3 and sizes == {(960, 540)}, f"1280x720 source is scaled to 960x540 ({sizes})")


def serve_receiver(port, ready, done):
    srv = socket.socket()
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("0.0.0.0", port))
    srv.listen(1)
    ready.set()
    srv.settimeout(240)
    # The receiver may first try the link-local boot address, before DHCP; that attempt connects through the
    # user network but never sends a request. Skip such empty connections and serve the first real one.
    request = b""
    while not request:
        try:
            conn, _ = srv.accept()
        except socket.timeout:
            done.set()
            return
        conn.settimeout(20)
        try:
            request = conn.recv(1024)
        except socket.timeout:
            request = b""
        print(f"  INFO  receiver request {len(request)} bytes at {time.time():.2f}", flush=True)
        if not request:
            conn.close()
    conn.sendall(b"HTTP/1.0 200 OK\r\nContent-Type: multipart/x-mixed-replace; boundary=orcastframe\r\n\r\n")

    def send(seq):
        buf = io.BytesIO()
        expected_image(seq, 320, 200).save(buf, "JPEG", quality=85)
        data = buf.getvalue()
        conn.sendall(f"--orcastframe\r\nContent-Type: image/jpeg\r\nContent-Length: {len(data)}\r\nX-Cast-Frame: {seq}\r\nX-Cast-Ms: 0\r\n\r\n".encode() + data + b"\r\n")

    for seq in range(6):
        send(seq)
        time.sleep(0.2)
    time.sleep(4.5)
    for seq in range(6, 10):
        send(seq)
        time.sleep(0.2)
    time.sleep(1)
    conn.close()
    done.set()


def receiver_checks(serial_path, deadline):
    text = ""
    while time.time() < deadline:
        text = open(serial_path, "rb").read().decode("latin-1")
        if "castrecv: closed" in text:
            break
        time.sleep(1)
    frames = re.findall(r"castrecv: frame seq=(\d+) size=(\d+)x(\d+) bytes=\d+ decode_ms=(\d+) age_ms=\d+ s=((?: [0-9a-f]{6})+)", text)
    check(len(frames) == 10, f"receiver decoded all 10 frames ({len(frames)})")
    worst = 0
    for seq, w, h, _, samples in frames:
        seq, w, h = int(seq), int(w), int(h)
        values = samples.split()
        for row in range(GRID_ROWS):
            for col in range(GRID_COLS):
                x = (2 * col + 1) * w // (2 * GRID_COLS)
                y = (2 * row + 1) * h // (2 * GRID_ROWS)
                got = tuple(int(values[row * GRID_COLS + col][i:i + 2], 16) for i in (0, 2, 4))
                want = expected(seq, x, y, w, h)
                worst = max(worst, max(abs(a - b) for a, b in zip(got, want)))
    check(frames and worst <= TOLERANCE_POINT, f"receiver pixels vs source at 32 sample points per frame: worst channel error {worst} (tolerance {TOLERANCE_POINT})")
    dec = [int(f[3]) for f in frames]
    print(f"  INFO  receiver JPEG decode 320x200: median {statistics.median(dec) if dec else 0} ms", flush=True)
    check("castrecv: frozen idle_ms=" in text, "receiver reports the frozen stream (counter-proof: stream paused 4.5 s)")
    check("castrecv: live again" in text, "receiver recovers when frames resume")
    check("castrecv: closed frames=10" in text, "receiver closes cleanly at the end of the stream")


def announce_check(ready, result):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(("0.0.0.0", 5354))
    s.settimeout(120)
    ready.set()
    # Three castd instances announce; keep the datagram of the instance named "gate".
    try:
        while True:
            data, _ = s.recvfrom(512)
            if data.endswith(b" gate\n"):
                result.append(data)
                return
    except socket.timeout:
        pass


if __name__ == "__main__":
    mode = sys.argv[1]
    if mode == "all":
        sender_port, freeze_port, big_port, recv_port = (int(v) for v in sys.argv[2:6])
        serial = sys.argv[6]
        ready, done, aready = threading.Event(), threading.Event(), threading.Event()
        announced = []
        threading.Thread(target=announce_check, args=(aready, announced), daemon=True).start()
        threading.Thread(target=serve_receiver, args=(recv_port, ready, done), daemon=True).start()
        aready.wait(5)
        sender_checks(sender_port, freeze_port, big_port, time.time() + 200)
        text = announced[0].decode(errors="replace") if announced else ""
        check(bool(re.match(r"ORCAST1 8554 320x200 gate\n", text)), f"discovery announce datagram arrives ({text.strip()!r})")
        done.wait(240)
        receiver_checks(serial, time.time() + 120)
        print(f"CAST-GATE: {sum(results)} ok, {len(results) - sum(results)} fail")
        sys.exit(0 if all(results) else 1)
