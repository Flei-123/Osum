#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""HTTP receiver for Osum crash reports: POST <any path ending in /crash>."""
import argparse
import http.server
import os
import socketserver
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crashstore  # noqa: E402


class Handler(http.server.BaseHTTPRequestHandler):
    root = ""

    def log_message(self, fmt, *args):
        pass

    def reply(self, code, text):
        data = (text + "\n").encode()
        self.send_response(code)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def read_body(self):
        try:
            n = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            return None
        if n <= 0 or n > crashstore.MAX_BYTES:
            return None
        return self.rfile.read(n)

    def do_POST(self):
        if not self.path.rstrip("/").endswith("/crash"):
            self.reply(404, "only /crash accepts reports")
            return
        raw = self.read_body()
        if raw is None:
            self.reply(413, "missing or oversized body")
            return
        try:
            device, sig, is_new = crashstore.store(Handler.root, raw)
        except crashstore.BadReport as e:
            self.reply(400, str(e))
            return
        sys.stderr.write("crashsrv: %s %s %s\n" % (device, sig, "new" if is_new else "repeat"))
        sys.stderr.flush()
        self.reply(200, "stored %s %s" % (device, sig))


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--bind", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8096)
    ap.add_argument("--root", default="/root/jarvis/data/crashreports")
    a = ap.parse_args()
    os.makedirs(a.root, exist_ok=True)
    Handler.root = a.root
    with Server((a.bind, a.port), Handler) as s:
        sys.stderr.write("crashsrv: listening on %s:%d, root %s\n" % (a.bind, a.port, a.root))
        sys.stderr.flush()
        s.serve_forever()


if __name__ == "__main__":
    main()
