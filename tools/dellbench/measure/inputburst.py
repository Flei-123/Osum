import os
import socket
import json
import sys
import time

SOCKET_PATH = os.path.join(os.environ.get("BENCH_DIR", "/opt/osumbench"), "run", "qmp.sock")
QCODES = [chr(code) for code in range(ord("a"), ord("z") + 1)]
HOLD_SECONDS = 0.002


def connect():
    sock = socket.socket(socket.AF_UNIX)
    sock.connect(SOCKET_PATH)
    stream = sock.makefile("rw")
    stream.readline()
    send(stream, {"execute": "qmp_capabilities"})
    return stream


def send(stream, request):
    stream.write(json.dumps(request) + "\n")
    stream.flush()
    while True:
        reply = json.loads(stream.readline())
        if "return" in reply or "error" in reply:
            return reply


def key_event(qcode, down):
    return {"type": "key", "data": {"down": down, "key": {"type": "qcode", "data": qcode}}}


def type_keys(stream, count, gap_seconds):
    for index in range(count):
        qcode = QCODES[index % len(QCODES)]
        send(stream, {"execute": "input-send-event", "arguments": {"events": [key_event(qcode, True)]}})
        time.sleep(HOLD_SECONDS)
        send(stream, {"execute": "input-send-event", "arguments": {"events": [key_event(qcode, False)]}})
        time.sleep(gap_seconds)


def move_mouse(stream, count, gap_seconds):
    for index in range(count):
        delta = 3 if index % 2 == 0 else -3
        events = [{"type": "rel", "data": {"axis": "x", "value": delta}}]
        send(stream, {"execute": "input-send-event", "arguments": {"events": events}})
        time.sleep(gap_seconds)


if __name__ == "__main__":
    kind, count, gap_ms = sys.argv[1], int(sys.argv[2]), float(sys.argv[3])
    session = connect()
    started = time.monotonic()
    (type_keys if kind == "keys" else move_mouse)(session, count, gap_ms / 1000)
    print(json.dumps({"kind": kind, "sent": count, "gap_ms": gap_ms, "seconds": round(time.monotonic() - started, 2)}))
