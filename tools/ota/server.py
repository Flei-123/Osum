#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Usage:
    server.py --root <verz> --cert <pem> --key <pem> [--port 8443]
    [--abbruch <file>:<oktette>] [--pid <file>]
    [--log <file>] [--einmal]
    [--drop-handshakes <n>] [--abort-times <n>]
    --abbruch <file>:<oktette>
    --brief <file>:<oktette>
    --einmal
    --drop-handshakes <n>   reset the first n TCP connections before any TLS byte (flaky network)
    --abort-times <n>       --abbruch/--kurz cut a file only the first n times it is requested
"""
import http.server
import os
import socket
import ssl
import sys
import threading
import time

ROOT = "."
NORANGE = False
ABBRUCH = {}
SHORT = {}
LOG = None
EINMAL = False
GETAN = threading.Event()
COUNTER = {"anfragen": 0, "oktette": 0}
DROP_HANDSHAKES = 0
ABORT_TIMES = None
ABORTED = {}


def protokoll(*w):
    line = " ".join(str(x) for x in w)
    if LOG:
        with open(LOG, "a") as f:
            f.write(line + "\n")
            f.flush()
    else:
        sys.stderr.write(line + "\n")
        sys.stderr.flush()


def reset_connection(sock):
    """Close with RST so the client sees a hard failure, not a clean end."""
    import struct
    try:
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
    except OSError:
        pass
    sock.close()


class FlakyServer(http.server.ThreadingHTTPServer):
    """TLS server whose first connections die before the handshake finishes."""
    tls_context = None
    drop_left = 0

    def get_request(self):
        while True:
            sock, addr = self.socket.accept()
            if self.drop_left > 0:
                self.drop_left -= 1
                protokoll("DROP-HANDSHAKE", addr[1])
                reset_connection(sock)
                continue
            tls = self.tls_context.wrap_socket(sock, server_side=True,
                                               do_handshake_on_connect=False)
            return tls, addr

    def finish_request(self, request, client_address):
        request.do_handshake()
        super().finish_request(request, client_address)

    def handle_error(self, request, client_address):
        protokoll("CONNECTION-ERROR", client_address[1])


class Hand(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0"

    def log_message(self, *a):
        pass

    def _hart_zu(self):
        try:
            roh = self.connection
            sock = getattr(roh, "_sock", None) or roh
            import struct
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER,
                            struct.pack("ii", 1, 0))
        except Exception:
            pass
        try:
            self.connection.close()
        except Exception:
            pass

    def _first_hits_only(self, name, kind, cut_at, total):
        """With --abort-times n a cut applies to the first n requests of a file; later ones pass."""
        if cut_at is None or ABORT_TIMES is None or cut_at >= total:
            return cut_at
        hits = ABORTED.get((name, kind), 0)
        if hits >= ABORT_TIMES:
            return None
        ABORTED[(name, kind)] = hits + 1
        return cut_at

    def do_HEAD(self):
        self.do_GET(only_header=True)

    def do_GET(self, only_header=False):
        COUNTER["anfragen"] += 1
        path_2 = self.path.split("?")[0]
        name = os.path.basename(path_2)
        file_2 = os.path.join(ROOT, name)
        rel = path_2.lstrip("/")
        if rel and ".." not in rel.split("/"):
            tief = os.path.join(ROOT, rel)
            if os.path.isfile(tief):
                file_2 = tief
                name = rel
        if not name or not os.path.isfile(file_2):
            protokoll("404", path_2)
            self.send_response(404)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return

        gesamt = os.path.getsize(file_2)
        von = 0
        part = False
        r = None if NORANGE else self.headers.get("Range")
        if r and r.startswith("bytes="):
            chunk = r[6:].split("-")[0].strip()
            if chunk.isdigit():
                von = int(chunk)
                part = von > 0 and von < gesamt
                if von >= gesamt:
                    protokoll("416", name, "von", von, "von", gesamt)
                    self.send_response(416)
                    self.send_header("Content-Range", "bytes */%d" % gesamt)
                    self.send_header("Content-Length", "0")
                    self.end_headers()
                    return

        len_2 = gesamt - von
        limit = ABBRUCH.get(name, ABBRUCH.get(os.path.basename(name)))
        limit = self._first_hits_only(name, "abbruch", limit, gesamt)
        self.send_response(206 if part else 200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(len_2))
        if part:
            self.send_header("Content-Range",
                             "bytes %d-%d/%d" % (von, gesamt - 1, gesamt))
        self.send_header("Accept-Ranges", "bytes")
        self.end_headers()
        if only_header:
            return

        geschrieben = 0
        kgrenze = SHORT.get(name, SHORT.get(os.path.basename(name)))
        kgrenze = self._first_hits_only(name, "kurz", kgrenze, gesamt)
        with open(file_2, "rb") as f:
            f.seek(von)
            while geschrieben < len_2:
                pos = von + geschrieben
                if kgrenze is not None and pos >= kgrenze:
                    protokoll("KURZ", name, "bei", pos,
                              "nach", geschrieben,
                              "von", len_2, "angekuendigt")
                    COUNTER["oktette"] += geschrieben
                    if EINMAL:
                        GETAN.set()
                    return
                if limit is not None and pos >= limit:
                    protokoll("ABBRUCH", name, "bei", pos,
                              "nach", geschrieben,
                              "von", len_2, "angekuendigt")
                    COUNTER["oktette"] += geschrieben
                    self._hart_zu()
                    if EINMAL:
                        GETAN.set()
                    return
                chunk = 4096
                if limit is not None:
                    chunk = min(chunk, limit - pos)
                if kgrenze is not None:
                    chunk = min(chunk, kgrenze - pos)
                chunk = min(chunk, len_2 - geschrieben)
                b = f.read(chunk)
                if not b:
                    break
                try:
                    self.wfile.write(b)
                except (BrokenPipeError, ConnectionResetError, ssl.SSLError):
                    protokoll("RISS", name, "nach", geschrieben)
                    return
                geschrieben += len(b)
        COUNTER["oktette"] += geschrieben
        protokoll("200" if not part else "206", name, "von", von,
                  "laenge", geschrieben, "gesamt", gesamt)
        if EINMAL:
            GETAN.set()


def main():
    global ROOT, LOG, EINMAL, NORANGE, DROP_HANDSHAKES, ABORT_TIMES
    port = 8443
    cert = key = None
    pid = None
    i = 1
    while i < len(sys.argv):
        a = sys.argv[i]
        if a == "--wurzel" and i + 1 < len(sys.argv):
            i += 1
            ROOT = sys.argv[i]
        elif a == "--cert" and i + 1 < len(sys.argv):
            i += 1
            cert = sys.argv[i]
        elif a == "--key" and i + 1 < len(sys.argv):
            i += 1
            key = sys.argv[i]
        elif a == "--port" and i + 1 < len(sys.argv):
            i += 1
            port = int(sys.argv[i])
        elif a == "--log" and i + 1 < len(sys.argv):
            i += 1
            LOG = sys.argv[i]
        elif a == "--pid" and i + 1 < len(sys.argv):
            i += 1
            pid = sys.argv[i]
        elif a == "--abbruch" and i + 1 < len(sys.argv):
            i += 1
            n, _, o = sys.argv[i].partition(":")
            ABBRUCH[n] = int(o)
        elif a == "--kurz" and i + 1 < len(sys.argv):
            i += 1
            n, _, o = sys.argv[i].partition(":")
            SHORT[n] = int(o)
        elif a == "--drop-handshakes" and i + 1 < len(sys.argv):
            i += 1
            DROP_HANDSHAKES = int(sys.argv[i])
        elif a == "--abort-times" and i + 1 < len(sys.argv):
            i += 1
            ABORT_TIMES = int(sys.argv[i])
        elif a == "--norange":
            NORANGE = True
        elif a == "--einmal":
            EINMAL = True
        else:
            print(__doc__)
            return 2
        i += 1
    if not cert or not key:
        print(__doc__)
        return 2

    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.minimum_version = ssl.TLSVersion.TLSv1_3
    ctx.load_cert_chain(cert, key)
    if DROP_HANDSHAKES > 0:
        srv = FlakyServer(("127.0.0.1", port), Hand)
        srv.tls_context = ctx
        srv.drop_left = DROP_HANDSHAKES
        srv.daemon_threads = True
    else:
        srv = http.server.ThreadingHTTPServer(("127.0.0.1", port), Hand)
        srv.daemon_threads = True
        srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
    if pid:
        with open(pid, "w") as f:
            f.write(str(os.getpid()))
    protokoll("START port=%d wurzel=%s abbruch=%s kurz=%s"
              % (port, ROOT, ABBRUCH or "-", SHORT or "-"))
    t = threading.Thread(target=srv.serve_forever, daemon=True)
    t.start()
    try:
        while not GETAN.is_set():
            time.sleep(0.2)
    except KeyboardInterrupt:
        pass
    protokoll("ENDE anfragen=%d oktette=%d"
              % (COUNTER["anfragen"], COUNTER["oktette"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
