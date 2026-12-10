import sys

ENTRY_PREFIXES = ("entry ", "/")
MODULE_PREFIXES = ("module ", "module_path:")

path = sys.argv[1]
lines = open(path).read().split("\n")
is_entry = lambda line: line.startswith(ENTRY_PREFIXES)
first = next(i for i, line in enumerate(lines) if is_entry(line) and not line.startswith("//"))
# All modules of the entry go (root image and kernel module): a leftover /osum.mb would become module 0,
# which the kernel reads as the root image.
end = next((i for i in range(first + 1, len(lines)) if is_entry(lines[i])), len(lines))
lines = lines[:first + 1] + [line for line in lines[first + 1:end] if not line.strip().startswith(MODULE_PREFIXES)] + lines[end:]
open(path, "w").write("\n".join(lines))
