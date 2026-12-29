#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Usage: server.py <cert.pem> <key.pem>

Serves cut-off and complete bodies over HTTP and HTTPS on two free ports, printed as "PORTS <http> <https>".
The path picks the case: /<framing>-<ending>, framing = length|chunked|close, ending = fin|reset|notify|short.
"""
import socket
import ssl
import struct
import sys
import threading
import time

BODY = b"x" * 100000
HALF = len(BODY) // 2


def reply(framing, sent):
    head = b"HTTP/1.1 200 OK\r\nConnection: close\r\n"
    if framing == "length":
        return head + b"Content-Length: %d\r\n\r\n" % len(BODY) + sent
    if framing == "chunked":
        last = b"0\r\n\r\n" if len(sent) == len(BODY) else b""
        return head + b"Transfer-Encoding: chunked\r\n\r\n%x\r\n" % len(sent) + sent + b"\r\n" + last
    return head + b"\r\n" + sent


def reset(conn):
    conn.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))


def serve_one(conn, context):
    try:
        if context:
            conn = context.wrap_socket(conn, server_side=True)
        framing, ending = conn.recv(4096).split()[1].decode().strip("/").split("-")
        conn.sendall(reply(framing, BODY[:HALF] if ending in ("short", "reset") else BODY))
        if ending == "reset":
            time.sleep(0.3)  # lets the client read what was sent before the reset discards it
            reset(conn)
        elif context and ending == "notify":
            conn = conn.unwrap()
    except (OSError, ssl.SSLError, ValueError, IndexError):
        pass  # the client's verdict is what the gate checks
    finally:
        conn.close()


def listen(context):
    server = socket.create_server(("127.0.0.1", 0))

    def loop():
        while True:
            conn, _ = server.accept()
            threading.Thread(target=serve_one, args=(conn, context), daemon=True).start()

    threading.Thread(target=loop, daemon=True).start()
    return server.getsockname()[1]


def main():
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.minimum_version = ssl.TLSVersion.TLSv1_3  # the Firn TLS client speaks nothing older with this server
    context.load_cert_chain(sys.argv[1], sys.argv[2])
    print("PORTS %d %d" % (listen(None), listen(context)), flush=True)
    threading.Event().wait()


if __name__ == "__main__":
    main()
