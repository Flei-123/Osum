#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""HTTPS test server for the developer chain: git smart HTTP with push plus a static pip index."""
import argparse
import http.server
import os
import ssl
import subprocess
import urllib.parse

GIT_PREFIX = "/git/"


class Handler(http.server.SimpleHTTPRequestHandler):
    protocol_version = "HTTP/1.0"
    repos = "."

    def do_GET(self):
        if self.path.startswith(GIT_PREFIX):
            self.run_git()
        else:
            super().do_GET()

    def do_POST(self):
        if self.path.startswith(GIT_PREFIX):
            self.run_git()
        else:
            self.send_error(405)

    def read_body(self):
        if "chunked" not in self.headers.get("Transfer-Encoding", ""):
            return self.rfile.read(int(self.headers.get("Content-Length", "0") or "0"))
        body = b""
        while True:
            size = int(self.rfile.readline().split(b";")[0], 16)
            if size == 0:
                self.rfile.readline()
                return body
            body += self.rfile.read(size)
            self.rfile.readline()

    def run_git(self):
        url = urllib.parse.urlsplit(self.path)
        body = self.read_body()
        env = dict(os.environ, GIT_PROJECT_ROOT=self.repos, GIT_HTTP_EXPORT_ALL="1",
                   PATH_INFO=url.path[len(GIT_PREFIX) - 1:], QUERY_STRING=url.query, REQUEST_METHOD=self.command,
                   CONTENT_TYPE=self.headers.get("Content-Type", ""), CONTENT_LENGTH=str(len(body)),
                   HTTP_CONTENT_ENCODING=self.headers.get("Content-Encoding", ""), REMOTE_USER="gate")
        reply = subprocess.run(["git", "http-backend"], input=body, env=env, capture_output=True, check=True).stdout
        head, _, payload = reply.partition(b"\r\n\r\n")
        fields = [line.split(": ", 1) for line in head.decode().split("\r\n")]
        status = next((value for key, value in fields if key == "Status"), "200 OK")
        self.send_response(int(status.split()[0]))
        for key, value in fields:
            if key != "Status":
                self.send_header(key, value)
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


def main():
    parser = argparse.ArgumentParser()
    for name in ("--root", "--repos", "--cert", "--key"):
        parser.add_argument(name, required=True)
    parser.add_argument("--port", type=int, required=True)
    args = parser.parse_args()
    Handler.repos = os.path.abspath(args.repos)
    server = http.server.ThreadingHTTPServer(("0.0.0.0", args.port),
                                             lambda *a: Handler(*a, directory=args.root))
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(args.cert, args.key)
    server.socket = context.wrap_socket(server.socket, server_side=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
