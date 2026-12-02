import sys

path = sys.argv[1]
lines = open(path).read().split("\n")
first = next(i for i, line in enumerate(lines) if line.startswith("entry "))
for i in range(first + 1, len(lines)):
    if lines[i].startswith("entry "):
        break
    if lines[i].startswith("module "):
        del lines[i]
        break
open(path, "w").write("\n".join(lines))
