"""word.py <run> <id>: the box of an element of the explorer (its `rect id=`) on the screen, as `x y w h`."""
import re
import sys

text = open(sys.argv[1] + "/serial.txt", "rb").read().decode("latin1")
gx, gy = map(int, re.findall(r"explorer: geom x=(\d+) y=(\d+)", text)[-1])
rect = re.findall(r"explorer: rect id=%s kind=\d+ x=(\d+) y=(\d+) w=(\d+) h=(\d+)" % sys.argv[2], text)[0]
x, y, w, h = map(int, rect)
print(gx + x, gy + y, w, h)
