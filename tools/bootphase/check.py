import sys

DONE = (0, 200, 0)
CURRENT = (255, 180, 0)
STRIP_ROWS = 110


def read_ppm(path):
    with open(path, "rb") as f:
        data = f.read()
    fields = data.split(None, 4)
    width, height = int(fields[1]), int(fields[2])
    return width, height, fields[4][-width * height * 3:]


def count_colors(path):
    width, height, pixels = read_ppm(path)
    done = current = 0
    for y in range(height - STRIP_ROWS, height):
        row = pixels[y * width * 3:(y + 1) * width * 3]
        for x in range(0, width * 3, 3):
            rgb = (row[x], row[x + 1], row[x + 2])
            done += rgb == DONE
            current += rgb == CURRENT
    return done, current


def main():
    done, current = count_colors(sys.argv[1])
    print("done=%d current=%d" % (done, current))


main()
