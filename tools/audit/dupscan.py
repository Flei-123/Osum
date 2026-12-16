import hashlib
import re

import srctree

FN_START_RE = re.compile(r"^(?:pub )?fn (\w+)\s*\(", re.M)
COMMENT_RE = re.compile(r"//.*")
MIN_BODY_LINES = 6

# Helper families that should exist once (kernel/lib or lib/) and be imported.
HELPER_FAMILIES = {
    "string": re.compile(r"^(str_?(len|eq|cmp|copy|cpy|starts|prefix)|streq|memeq|"
                         r"atoi|atou|parse_u(32|64|dec|int)|to_lower|lower)$"),
    "number_format": re.compile(r"^(u64_to_dec|fmt_u(32|64|dec)|put_(dec|hex|u64)|"
                                r"utoa|itoa|hex_digit|dec_len)$"),
    "config_parse": re.compile(r"^(parse_(conf|kv|line|key|value|cfg)|read_(conf|kv|key|cfg)|"
                               r"conf_(get|read|value|find)|kv_(get|find|read))$"),
    "ring_buffer": re.compile(r"^(ring_(put|push|get|pop|init|len|full|empty)|rb_(put|get|push|pop))$"),
    "lock": re.compile(r"^(spin_?lock|spin_?unlock|lock_acquire|lock_release|acquire|release)$"),
    "path": re.compile(r"^(path_(join|base|dir|name|ext)|basename|dirname|join_path)$"),
}


def functions(text):
    starts = [(m.start(), m.group(1)) for m in FN_START_RE.finditer(text)]
    for pos, name in starts:
        end = text.find("\n}", pos)
        if end < 0:
            continue
        yield name, text[pos:end + 2]


def normalized(name, body):
    lines = []
    for raw in body.splitlines()[1:]:
        line = COMMENT_RE.sub("", raw).strip()
        if line:
            lines.append(line.replace(name, "_F"))
    return lines


def body_clusters(root, files):
    groups = {}
    for rel in files:
        for name, body in functions(srctree.read_text(root, rel)):
            lines = normalized(name, body)
            if len(lines) < MIN_BODY_LINES:
                continue
            key = hashlib.sha1("\n".join(lines).encode()).hexdigest()
            groups.setdefault(key, []).append((rel, name, len(lines)))
    clusters = []
    for members in groups.values():
        if len({m[0] for m in members}) >= 2:
            clusters.append(sorted(members))
    return sorted(clusters, key=lambda c: -c[0][2] * (len(c) - 1))


def duplicated_lines(clusters):
    return sum(c[0][2] * (len(c) - 1) for c in clusters)


def helper_definitions(root, files):
    found = {family: [] for family in HELPER_FAMILIES}
    for rel in files:
        for name, _ in functions(srctree.read_text(root, rel)):
            for family, pattern in HELPER_FAMILIES.items():
                if pattern.match(name):
                    found[family].append((rel, name))
    return found
