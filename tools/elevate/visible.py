import re
import sys

from PIL import Image

MIN_CHANGED_PERCENT = 60


def layout_rect(line):
    values = {key: int(val) for key, val in re.findall(r"\b(x|y|w|h)=(\d+)", line)}
    return values["x"], values["y"], values["w"], values["h"]


def changed_percent(before, after, rect):
    x, y, w, h = rect
    a = before.convert("RGB").crop((x, y, x + w, y + h)).tobytes()
    b = after.convert("RGB").crop((x, y, x + w, y + h)).tobytes()
    pixels = len(a) // 3
    changed = sum(1 for i in range(pixels) if a[3 * i:3 * i + 3] != b[3 * i:3 * i + 3])
    return 100 * changed // max(pixels, 1)


def main():
    before = Image.open(sys.argv[1])
    after = Image.open(sys.argv[2])
    rect = layout_rect(sys.argv[3])
    percent = changed_percent(before, after, rect)
    print("dialog rect %d,%d %dx%d changed=%d%%" % (rect + (percent,)))
    if percent >= MIN_CHANGED_PERCENT:
        print("VISIBLE-OK")


main()
