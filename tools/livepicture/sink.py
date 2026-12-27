#!/usr/bin/env python3
"""JARVIS server stand-in for the live picture: the fake bridge plus one WebSocket that takes the video.

Environment: LIVE_OUT = directory for video.h264 and packets.txt, LIVE_SECONDS = length of the run.
`packets.txt` has one line per packet: arrival time, flags, width, height, device milliseconds, bytes.
"""
import base64
import hashlib
import os
import struct
import sys
import threading
import time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bridgerecon"))
import fakebridge  # noqa: E402

GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
HEAD = struct.Struct(">BBHHI")
OUT = os.environ["LIVE_OUT"]
SECONDS = float(os.environ.get("LIVE_SECONDS", "12"))
# (second, message): typed letters make pictures, `key` must be answered with a keyframe, `stop` ends the stream.
SCRIPT = [(2 + i * 0.05, "input type\n%s" % "abcdefgh"[i % 8]) for i in range(80)]
SCRIPT += [(6.5, "input mouse 300 200")]
SCRIPT += [(7.0, "key"), (8.0, "slow"), (SECONDS, "stop")]


def frame(text):
    data = text.encode()
    return bytes([0x81, len(data)]) + data


class Handler(fakebridge.Handler):
    def do_GET(self):
        accept = base64.b64encode(hashlib.sha1((self.headers["Sec-WebSocket-Key"] + GUID).encode()).digest()).decode()
        fakebridge.record("UPGRADE %s host=%s" % (self.path, self.headers["Host"]))
        self.wfile.write(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                          "Sec-WebSocket-Accept: %s\r\n\r\n" % accept).encode())
        self.wfile.flush()
        threading.Thread(target=self.play_script, daemon=True).start()
        try:
            self.receive()
        except (EOFError, OSError) as e:
            fakebridge.record("STREAM-ERROR %r" % e)
        fakebridge.record("STREAM-END")
        self.close_connection = True

    def play_script(self):
        start = time.time()
        for second, message in SCRIPT:
            time.sleep(max(0, start + second - time.time()))
            fakebridge.record("SEND %s" % message)
            self.connection.sendall(frame(message))

    def exactly(self, n):
        data = self.rfile.read(n)
        if len(data) < n:
            raise EOFError("closed")
        return data

    def message(self):
        head = self.exactly(2)
        n = head[1] & 127
        if n == 126:
            n = struct.unpack(">H", self.exactly(2))[0]
        elif n == 127:
            n = struct.unpack(">Q", self.exactly(8))[0]
        mask = self.exactly(4)
        data = self.exactly(n)
        key = int.from_bytes((mask * (n // 4 + 1))[:n], "big")
        return head[0] & 15, (int.from_bytes(data, "big") ^ key).to_bytes(n, "big")

    def receive(self):
        with open(os.path.join(OUT, "video.h264"), "wb") as video, open(os.path.join(OUT, "packets.txt"), "w") as log:
            while True:
                op, data = self.message()
                if op == 8:
                    return
                if op != 2:
                    continue
                version, flags, width, height, ms = HEAD.unpack_from(data)
                log.write("%.3f %d %d %d %d %d\n" % (time.time(), flags, width, height, ms, len(data)))
                log.flush()
                video.write(data[HEAD.size:])
                video.flush()


if __name__ == "__main__":
    sys.exit(fakebridge.main(Handler))
