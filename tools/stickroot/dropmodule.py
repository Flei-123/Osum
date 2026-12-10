import sys

ENTRY_PREFIXES = ("entry ", "/")
MODULE_PREFIXES = ("module ", "module_path:")

path = sys.argv[1]
lines = open(path).read().split("\n")
is_entry = lambda line: line.startswith(ENTRY_PREFIXES)
first = next(i for i, line in enumerate(lines) if is_entry(line) and not line.startswith("//"))
for i in range(first + 1, len(lines)):
    if is_entry(lines[i]):
        break
    if lines[i].strip().startswith(MODULE_PREFIXES):
        del lines[i]
        break
open(path, "w").write("\n".join(lines))
