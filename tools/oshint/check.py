import sys

MIN_TOAST_PIXELS = 400
MAX_QUIET_PIXELS = 60
MAX_CENTER_OFFSET = 0.1
MIN_CENTER_Y = 0.6
MAX_BOX_WIDTH = 0.4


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
    box = [width, height, -1, -1]
    for y in range(height):
        row = y * width * 3
        if before[row:row + width * 3] == after[row:row + width * 3]:
            continue
        for x in range(width):
            i = row + x * 3
            if before[i:i + 3] != after[i:i + 3]:
                count += 1
                box = [min(box[0], x), min(box[1], y), max(box[2], x), max(box[3], y)]
    return count, box


def placed_bottom_center(box, width, height):
    if box[2] < 0:
        return False
    center_x = (box[0] + box[2]) / 2
    center_y = (box[1] + box[3]) / 2
    box_width = box[2] - box[0] + 1
    return (abs(center_x - width / 2) <= width * MAX_CENTER_OFFSET
            and center_y >= height * MIN_CENTER_Y
            and box_width <= width * MAX_BOX_WIDTH)


def main():
    mode, before_path, after_path = sys.argv[1:4]
    width, height, before = load(before_path)
    _, _, after = load(after_path)
    count, box = changed_pixels(before, after, width, height)
    if mode == "toast":
        ok = count >= MIN_TOAST_PIXELS and placed_bottom_center(box, width, height)
    elif mode == "elsewhere":
        ok = count >= MIN_TOAST_PIXELS and not placed_bottom_center(box, width, height)
    else:
        ok = count <= MAX_QUIET_PIXELS
    print("  %s  %s: %d changed pixels, box %s" % ("OK  " if ok else "FAIL", mode, count, box))
    sys.exit(0 if ok else 1)


main()
