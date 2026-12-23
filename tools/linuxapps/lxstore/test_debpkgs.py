#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import hashlib
import os
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import mkdebpkgs
import mkpkgs
import post

LINK_DIR = "usr/lib/x86_64-linux-gnu"
CONTENT = {"usr/bin/demo": "#!/bin/sh\n", "usr/share/doc/demo/LICENSE-APACHE": "Apache\n",
           "usr/share/doc/demo/README.md": "readme\n", LINK_DIR + "/libdemo.so": "so\n"}


def make_deb(work):
    tree = os.path.join(work, "tree")
    control = "Package: demo\nVersion: 1\nArchitecture: amd64\nMaintainer: t\nDescription: demo\n"
    for rel, text in dict(CONTENT, **{"DEBIAN/control": control}).items():
        path = os.path.join(tree, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(text)
    deb = os.path.join(work, "demo.deb")
    subprocess.run(["dpkg-deb", "--root-owner-group", "-b", tree, deb], check=True, capture_output=True)
    return deb


class DebAppTest(unittest.TestCase):
    def test_stage_keeps_licences_and_leaves_runtime_paths_alone(self):
        with tempfile.TemporaryDirectory() as work:
            deb = make_deb(work)
            with open(deb, "rb") as handle:
                sha = hashlib.sha256(handle.read()).hexdigest()
            app = {"name": "demo", "source": "deb:%s:https://example.invalid/demo.deb" % sha}
            root = os.path.join(work, "root")
            os.makedirs(root)
            # The verified cache entry stands in for the download.
            mkdebpkgs.stage_app(app, root, work)
            self.assertTrue(os.path.isfile(os.path.join(root, "usr/share/licenses/demo/demo/LICENSE-APACHE")))
            self.assertFalse(os.path.exists(os.path.join(root, "usr/share/doc")))
            self.assertFalse(os.path.lexists(os.path.join(root, "lib")))

    def test_postinst_config_templates_reach_etc(self):
        with tempfile.TemporaryDirectory() as root:
            template = os.path.join(root, "usr/lib/libreoffice/share/.registry/main.xcd")
            os.makedirs(os.path.dirname(template))
            with open(template, "w", encoding="utf-8") as handle:
                handle.write("<registry/>")
            post.install_config_templates(root)
            self.assertTrue(os.path.isfile(os.path.join(root, "etc/libreoffice/registry/main.xcd")))

    def test_config_names_the_runtime_and_checks_the_real_binary(self):
        app = {"command": "/usr/lib/office/soffice.bin --nologo", "env": "A=1"}
        config = mkpkgs.app_config(app, ["runtime-x"]).splitlines()
        self.assertIn("check=/usr/lib/office/soffice.bin", config)
        self.assertIn("proc=soffice.", config)
        self.assertIn("needs=runtime-x", config)

    def test_registry_rows_are_complete(self):
        apps = mkpkgs.read_registry(mkdebpkgs.REGISTRY, mkpkgs.DEB_COLUMNS)
        self.assertTrue(apps)
        for app in apps:
            self.assertRegex(app["source"], r"^(set:\w+|deb:[0-9a-f]{64}:https://\S+\.deb)$", app["name"])
            shown = (app["title"] + app["summary"] + app["keys"]).lower()
            self.assertNotIn("artcraft", shown, "trademark in the store listing of " + app["name"])


if __name__ == "__main__":
    unittest.main()
