# SPDX-License-Identifier: GPL-2.0-only
"""Generated data that Debian maintainer scripts would create; the guest never runs those scripts."""
import os
import shutil
import subprocess

SCHEMA_DIR = "usr/share/glib-2.0/schemas"
MIME_DIR = "usr/share/mime"
# (shipped template, live config) pairs a postinst copies with ucf; LibreOffice aborts without main.xcd.
# Configuration of this repository that lands in the runtime: (file in ./etc, directory in the guest).
OWN_CONFIG = (("orientos-system.conf", "etc/dbus-1"),)
OWN_CONFIG_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "etc")
CONFIG_TEMPLATES = (("usr/lib/libreoffice/share/.registry", "etc/libreoffice/registry"),)


def install_config_templates(stage):
    for source, target in CONFIG_TEMPLATES:
        path = os.path.join(stage, source)
        if os.path.isdir(path):
            shutil.copytree(path, os.path.join(stage, target), dirs_exist_ok=True)


def install_own_config(stage):
    for name, directory in OWN_CONFIG:
        os.makedirs(os.path.join(stage, directory), exist_ok=True)
        shutil.copy(os.path.join(OWN_CONFIG_DIR, name), os.path.join(stage, directory, name))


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
    install_config_templates(stage)
    install_own_config(stage)
    compile_schemas(stage)
    build_mime_cache(stage)
