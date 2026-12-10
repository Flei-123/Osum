import re
import sys

EXPECTED = (0x40, 0x40, 0x80)
TOLERANCE = 6
MIN_COMMITS = 5
SAMPLE = re.compile(r"wayd-trace dmpx \d+ \d+ \d+ (\d+)")
CLIENT_ERROR = re.compile(r"Assertion failed|EGL user error|failed to create|failed to get|fatal|cannot|unable")
NOISE = re.compile(r"^(sys:|wayd)")


def channels(pixel):
    return ((pixel >> 16) & 0xFF, (pixel >> 8) & 0xFF, pixel & 0xFF)


def near(pixel):
    return all(abs(a - b) <= TOLERANCE for a, b in zip(channels(pixel), EXPECTED))


def index_of(lines, prefix):
    return next((i for i, line in enumerate(lines) if line.startswith(prefix)), None)


def samples_in(lines):
    return [int(m.group(1)) for m in map(SAMPLE.search, lines) if m]


def main(path):
    with open(path, encoding="utf-8", errors="replace") as handle:
        lines = handle.read().splitlines()
    begin, end = index_of(lines, "EGLG a output"), index_of(lines, "EGLG a end")
    if begin is None or end is None:
        print("samples=0 matching=0 first=none")
        print("commits_ok=0\nimport_failed=0\nclient_errors=1\ndmabuf_without_arg=1\nvirgl_driver=0\nplain_connected=0")
        return
    phase_a = lines[begin + 1:end]
    samples = samples_in(phase_a)
    good = [pixel for pixel in samples if near(pixel)]
    print("samples=%d matching=%d first=%s" % (len(samples), len(good), hex(samples[0]) if samples else "none"))
    print("commits_ok=%d" % (1 if len(good) >= MIN_COMMITS else 0))
    print("import_failed=%d" % sum(1 for line in lines if "buffer import FAILED" in line))
    print("client_errors=%d" % sum(1 for line in phase_a if not NOISE.match(line) and CLIENT_ERROR.search(line)))
    print("dmabuf_without_arg=%d" % len(samples_in(lines[end + 1:])))
    print("virgl_driver=%d" % sum(1 for line in lines if "using driver virtio_gpu" in line))
    print("plain_connected=%d" % sum(1 for line in lines[end + 1:] if line.startswith("wayd: connected")))


main(sys.argv[1])
