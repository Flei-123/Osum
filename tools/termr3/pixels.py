import sys

WINDOW = (60, 40, 822, 555)
BODY = (62, 106, 820, 553)
TEXT_LUMA = 150
MIN_TEXT_PIXELS = 300
MAX_OUTSIDE_TEXT_PIXELS = 0
OUTSIDE = (850, 120, 1700, 900)


def read_ppm(path):
    data = open(path, "rb").read()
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
    pos += 1
    return int(fields[1]), int(fields[2]), data[pos:]


def count_bright(pixels, width, box):
    x0, y0, x1, y1 = box
    n = 0
    for y in range(y0, y1):
        row = y * width * 3
        for x in range(x0, x1):
            r, g, b = pixels[row + x * 3:row + x * 3 + 3]
            if (r * 3 + g * 6 + b) // 10 >= TEXT_LUMA:
                n += 1
    return n


def main():
    width, height, pixels = read_ppm(sys.argv[1])
    if width < OUTSIDE[2] or height < WINDOW[3]:
        print("PIXELS_SIZE=%dx%d too small" % (width, height))
        return 1
    inside = count_bright(pixels, width, BODY)
    outside = count_bright(pixels, width, OUTSIDE)
    print("PIXELS_INSIDE=%d PIXELS_OUTSIDE=%d" % (inside, outside))
    return 0 if inside >= MIN_TEXT_PIXELS and outside <= MAX_OUTSIDE_TEXT_PIXELS else 1


sys.exit(main())
