#!/usr/bin/env python3
"""Gives every re-exported type alias of the staged OrientOS modules a module-qualified name.

Compiler workaround: firnc (up to 0.1.6161) does not count `type X = m.X` as a declaration of its file. When any
Certus module declares a `gc class`/enum/interface called X, the alias module's own X is renamed to that one and
`alias_module.X` disappears (F0206). Delete this pass once the pinned Firn has the fix; tools/certusbuild/run.sh
goes red at that point.
"""
import os
import re
import sys

ALIAS = re.compile(r'^type ([A-Za-z_][A-Za-z0-9_]*) = [A-Za-z0-9_]+\.\1\s*$', re.M)


def staged_sources(build):
    """Real files only: symlinks point into Certus or a toolchain and are not ours to edit."""
    for folder, _, names in os.walk(build):
        for name in names:
            path = os.path.join(folder, name)
            if name.endswith('.fi') and not os.path.islink(path):
                yield path


def read_text(path):
    with open(path, encoding='latin1') as f:
        return f.read()


def renames_of(texts):
    """(module, alias) -> new name, for every re-export alias."""
    found = {}
    for path, text in texts.items():
        module = os.path.basename(path)[:-3]
        for name in ALIAS.findall(text):
            found[(module, name)] = '%s_%s' % (module, name)
    return found


def qualify(path, text, renames):
    module = os.path.basename(path)[:-3]
    for (owner, name), new in renames.items():
        if owner == module:
            # Only the bare name: `target.Name` on the right of the alias keeps its spelling.
            text = re.sub(r'(?<![A-Za-z0-9_.])%s\b' % name, new, text)
        else:
            text = re.sub(r'(?<![A-Za-z0-9_.])%s\.%s\b' % (owner, name), '%s.%s' % (owner, new), text)
    return text


def main(argv):
    build = os.path.abspath(argv[1])
    texts = {path: read_text(path) for path in staged_sources(build)}
    renames = renames_of(texts)
    for path, text in texts.items():
        changed = qualify(path, text, renames)
        if changed != text:
            with open(path, 'w', encoding='latin1') as f:
                f.write(changed)
    print('qualifyaliases: %d aliases qualified' % len(renames))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
