# SPDX-License-Identifier: GPL-2.0-only
"""Generated data that Debian maintainer scripts would create; the guest never runs those scripts."""
import os
import subprocess

SCHEMA_DIR = "usr/share/glib-2.0/schemas"
MIME_DIR = "usr/share/mime"


def compile_schemas(stage):
    """GTK aborts at startup when gschemas.compiled is missing for a schema it opens."""
    path = os.path.join(stage, SCHEMA_DIR)
    if os.path.isdir(path):
        subprocess.run(["glib-compile-schemas", path], check=True)


def build_mime_cache(stage):
    path = os.path.join(stage, MIME_DIR)
    if os.path.isdir(path):
        subprocess.run(["update-mime-database", path], check=True, capture_output=True)


def run_all(stage):
    compile_schemas(stage)
    build_mime_cache(stage)
