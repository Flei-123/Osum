ENTRY_PREFIX = "entry "
CMDLINE_PREFIX = "cmdline "
MAX_ENTRIES = 16


def parse(text):
    head, entries = [], []
    for line in text.split("\n"):
        if line.startswith(ENTRY_PREFIX):
            entries.append([line])
        elif not line.strip():
            continue
        elif entries:
            entries[-1].append(line)
        else:
            head.append(line)
    return head, entries


def render(head, entries):
    blocks = ["\n".join(head)] if head else []
    blocks += ["\n".join(entry) for entry in entries]
    return "\n\n".join(blocks) + "\n"


def load(path):
    with open(path) as handle:
        return parse(handle.read())


def save(path, head, entries):
    with open(path, "w") as handle:
        handle.write(render(head, entries))


def title(entry):
    return entry[0][len(ENTRY_PREFIX):]


def retitle(entry, new_title):
    return [ENTRY_PREFIX + new_title] + entry[1:]


def is_cmdline(line):
    return line.startswith(CMDLINE_PREFIX)


def cmdline_words(line):
    return line.split()[1:]


def make_cmdline(words):
    return CMDLINE_PREFIX + " ".join(words)


def map_cmdline(entry, convert):
    return [make_cmdline(convert(cmdline_words(line))) if is_cmdline(line) else line for line in entry]


def find_entry(entries, wanted_title):
    for index, entry in enumerate(entries):
        if title(entry) == wanted_title:
            return index
    raise SystemExit("menucfg: no entry titled %r" % wanted_title)


if __name__ == "__main__":
    import sys

    cfg_head, cfg_entries = load(sys.argv[1])
    save(sys.argv[1], cfg_head, cfg_entries[:int(sys.argv[2])])
