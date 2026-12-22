#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Fixtures of the developer chain: a bare C repository, a wheel index and an npm tarball."""
import base64
import hashlib
import io
import json
import os
import subprocess
import sys
import tarfile
import tempfile
import zipfile

C_SOURCE = '#include <stdio.h>\nint main(void) {\n    puts("cbuild-ok");\n    return 0;\n}\n'
MAKEFILE = "hello: main.c\n\t$(CC) -Wall -O2 -o hello main.c\n"
SCRIPT = '#!/usr/bin/env python3\nimport sys\nprint("envpython-ok", sys.version_info[0])\n'
WHEEL = "devhello-1.0-py3-none-any.whl"


def repository(path):
    subprocess.run(["git", "init", "-q", "--bare", "-b", "main", path], check=True)
    subprocess.run(["git", "-C", path, "config", "http.receivepack", "true"], check=True)
    with tempfile.TemporaryDirectory() as work:
        subprocess.run(["git", "clone", "-q", path, work], check=True, capture_output=True)
        for name, text, mode in (("main.c", C_SOURCE, 0o644), ("Makefile", MAKEFILE, 0o644),
                                 ("tool.py", SCRIPT, 0o755)):
            with open(os.path.join(work, name), "w", encoding="utf-8") as handle:
                handle.write(text)
            os.chmod(os.path.join(work, name), mode)
        subprocess.run(["git", "-C", work, "add", "."], check=True)
        subprocess.run(["git", "-C", work, "commit", "-qm", "initial"], check=True)
        subprocess.run(["git", "-C", work, "push", "-q", "origin", "HEAD:main"], check=True)


def record(name, data):
    digest = base64.urlsafe_b64encode(hashlib.sha256(data).digest()).rstrip(b"=").decode()
    return "%s,sha256=%s,%d\n" % (name, digest, len(data))


def wheel(index):
    info = "devhello-1.0.dist-info/"
    members = {
        "devhello.py": 'def main():\n    print("wheel-ok")\n',
        info + "METADATA": "Metadata-Version: 2.1\nName: devhello\nVersion: 1.0\n",
        info + "WHEEL": "Wheel-Version: 1.0\nGenerator: gate\nRoot-Is-Purelib: true\nTag: py3-none-any\n",
        info + "entry_points.txt": "[console_scripts]\ndevhello = devhello:main\n",
    }
    listing = "".join(record(name, text.encode()) for name, text in members.items())
    members[info + "RECORD"] = listing + info + "RECORD,,\n"
    folder = os.path.join(index, "devhello")
    os.makedirs(folder)
    with zipfile.ZipFile(os.path.join(folder, WHEEL), "w") as archive:
        for name, text in members.items():
            archive.writestr(name, text)
    with open(os.path.join(folder, "index.html"), "w", encoding="utf-8") as handle:
        handle.write('<html><body><a href="%s">%s</a></body></html>\n' % (WHEEL, WHEEL))


def npm_tarball(path):
    members = {
        "package/package.json": json.dumps({"name": "devnode", "version": "1.0.0", "bin": {"devnode": "cli.js"}}),
        "package/cli.js": '#!/usr/bin/env node\nconsole.log("npm-ok");\n',
    }
    with tarfile.open(path, "w:gz") as archive:
        for name, text in members.items():
            entry = tarfile.TarInfo(name)
            entry.size = len(text.encode())
            entry.mode = 0o644
            archive.addfile(entry, io.BytesIO(text.encode()))


def main():
    out = sys.argv[1]
    repository(os.path.join(out, "repos", "project.git"))
    wheel(os.path.join(out, "www", "simple"))
    npm_tarball(os.path.join(out, "devnode-1.0.0.tgz"))


if __name__ == "__main__":
    main()
