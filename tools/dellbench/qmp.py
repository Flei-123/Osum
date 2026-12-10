import json
import os
import socket
import sys

SOCKET_PATH = os.path.join(os.environ.get("BENCH_DIR", "/opt/osumbench"), "run", "qmp.sock")
READ_TIMEOUT_SECONDS = 15


def read_message(stream):
    while True:
        line = stream.readline()
        if not line:
            raise RuntimeError("qmp: connection closed")
        message = json.loads(line)
        if "event" not in message:
            return message


def execute(command, arguments=None):
    with socket.socket(socket.AF_UNIX) as sock:
        sock.settimeout(READ_TIMEOUT_SECONDS)
        sock.connect(SOCKET_PATH)
        stream = sock.makefile("rw")
        json.loads(stream.readline())
        for request in ({"execute": "qmp_capabilities"}, {"execute": command, "arguments": arguments or {}}):
            stream.write(json.dumps(request) + "\n")
            stream.flush()
            reply = read_message(stream)
        if "error" in reply:
            raise RuntimeError("qmp: " + reply["error"]["desc"])
        return reply["return"]


def main(argv):
    if len(argv) < 2:
        sys.exit("usage: qmp.py <command> [json-arguments] | qmp.py hmp <text>")
    if argv[1] == "hmp":
        print(execute("human-monitor-command", {"command-line": " ".join(argv[2:])}), end="")
        return
    arguments = json.loads(argv[2]) if len(argv) > 2 else None
    print(json.dumps(execute(argv[1], arguments)))


if __name__ == "__main__":
    main(sys.argv)
