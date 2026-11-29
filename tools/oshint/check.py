import sys

MIN_TOAST_PIXELS = 400
MAX_QUIET_PIXELS = 60


def load(path):
    with open(path, "rb") as handle:
        data = handle.read()
    fields = []
    pos = 0
    while len(fields) < 4:
        while data[pos:pos + 1].isspace():
            pos += 1
        end = pos
        while not data[end:end + 1].isspace():
            end += 1
        fields.append(data[pos:end])
        pos = end
    return int(fields[1]), int(fields[2]), data[pos + 1:]


def changed_pixels(before, after, width, height):
    count = 0
    for y in range(height):
        row = y * width * 3
        if before[row:row + width * 3] == after[row:row + width * 3]:
            continue
        for x in range(width):
            i = row + x * 3
            if before[i:i + 3] != after[i:i + 3]:
                count += 1
    return count


def main():
    mode, before_path, after_path = sys.argv[1:4]
    width, height, before = load(before_path)
    _, _, after = load(after_path)
    count = changed_pixels(before, after, width, height)
    if mode == "toast":
        ok = count >= MIN_TOAST_PIXELS
    else:
        ok = count <= MAX_QUIET_PIXELS
    print("  %s  %s: %d changed pixels" % ("OK  " if ok else "FAIL", mode, count))
    sys.exit(0 if ok else 1)


main()
