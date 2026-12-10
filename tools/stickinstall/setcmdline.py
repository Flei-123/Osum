import sys

CMDLINE_PREFIXES = ("cmdline ", "cmdline:")
ENTRY_PREFIXES = ("entry ", "/")

path, new_cmdline = sys.argv[1], sys.argv[2]
lines = open(path).read().split("\n")
first = next(i for i, line in enumerate(lines) if line.startswith(ENTRY_PREFIXES) and not line.startswith("//"))
for i in range(first + 1, len(lines)):
    if lines[i].startswith(ENTRY_PREFIXES):
        break
    if lines[i].lstrip().startswith(CMDLINE_PREFIXES):
        indent = lines[i][: len(lines[i]) - len(lines[i].lstrip())]
        lines[i] = indent + lines[i].lstrip().split(" ", 1)[0] + " " + new_cmdline
        break
else:
    sys.exit("no cmdline in the first entry")
open(path, "w").write("\n".join(lines))
