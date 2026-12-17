#!/usr/bin/env python3
"""HTTP server that answers with a huge body and then trickles one byte every few seconds.

Every single read of the client succeeds, so a per-read timeout never fires: only a total
transfer limit (fetch -t) or a kill from the supervisor/command timeout can end the transfer.
"""
import argparse
import socket
import threading
import time

BYTE_PERIOD_S = 5.0
CLAIMED_LENGTH = 100000000


def serve(connection):
    try:
        connection.settimeout(5.0)
        connection.recv(4096)
        head = "HTTP/1.1 200 OK\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % CLAIMED_LENGTH
        connection.sendall(head.encode())
        while True:
            time.sleep(BYTE_PERIOD_S)
            connection.sendall(b"x")
    except OSError:
        pass
    finally:
        connection.close()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--bind", required=True)
    parser.add_argument("--port", type=int, default=8080)
    args = parser.parse_args()
    listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    listener.bind((args.bind, args.port))
    listener.listen(4)
    while True:
        connection, _ = listener.accept()
        threading.Thread(target=serve, args=(connection,), daemon=True).start()


if __name__ == "__main__":
    main()
