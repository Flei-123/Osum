# SPDX-License-Identifier: GPL-2.0-only
"""Offline tests for the glibc runtime builder: closure, layout normalization, hash pinning."""
import hashlib
import os
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import debindex
import fetch
import mkruntime
import stage

INDEX = """Package: app
Depends: libc6 (>= 2.34), liba | libb

Package: libc6
Depends: libgcc

Package: libgcc

Package: liba
Depends: dpkg

Package: libb
Provides: virt

Package: dpkg
Depends: libc6

Package: wants-virt
Depends: virt
"""


class ClosureTests(unittest.TestCase):
    def setUp(self):
        self.index = debindex.parse_index(INDEX)

    def test_first_available_alternative_wins(self):
        names = debindex.closure(self.index, ["app"], {"dpkg"})
        self.assertEqual(names, ["app", "liba", "libc6", "libgcc"])

    def test_excluded_package_is_not_pulled_in(self):
        self.assertNotIn("dpkg", debindex.closure(self.index, ["app"], {"dpkg"}))
        self.assertIn("dpkg", debindex.closure(self.index, ["app"], set()))

    def test_virtual_package_resolves_to_provider(self):
        self.assertIn("libb", debindex.closure(self.index, ["wants-virt"], set()))

    def test_unknown_seed_and_unsatisfiable_group_raise(self):
        with self.assertRaises(KeyError):
            debindex.closure(self.index, ["nosuch"], set())
        broken = debindex.parse_index("Package: x\nDepends: ghost\n")
        with self.assertRaises(KeyError):
            debindex.closure(broken, ["x"], set())


class LockTests(unittest.TestCase):
    def test_lock_carries_what_the_desktop_bus_starts_and_loads(self):
        names = {entry[0] for entry in mkruntime.read_lock()}
        for package in ("dbus-daemon", "dbus-session-bus-common", "libnotify4"):
            self.assertIn(package, names)

    def test_seed_that_is_also_excluded_is_an_error(self):
        with tempfile.NamedTemporaryFile("w", suffix=".tsv") as handle:
            handle.write("seed\tdbus-daemon\nexclude\tdbus-daemon\n")
            handle.flush()
            with self.assertRaises(ValueError):
                mkruntime.read_seeds(handle.name)


class StageTests(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.root = self.dir.name

    def tearDown(self):
        self.dir.cleanup()

    def put(self, rel, data=b"x"):
        path = os.path.join(self.root, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as handle:
            handle.write(data)

    def test_lib_moves_under_usr_and_docs_are_pruned(self):
        self.put("lib/x86_64-linux-gnu/libz.so.1")
        self.put("usr/share/doc/pkg/copyright")
        self.put("usr/share/locale/de/LC_MESSAGES/x.mo")
        stage.normalize(self.root)
        self.assertTrue(os.path.exists(os.path.join(self.root, "usr/lib/x86_64-linux-gnu/libz.so.1")))
        self.assertFalse(os.path.exists(os.path.join(self.root, "usr/share/doc")))
        self.assertFalse(os.path.exists(os.path.join(self.root, "usr/share/locale")))

    def test_old_multiarch_path_stays_resolvable(self):
        self.put("lib/x86_64-linux-gnu/libc.so.6")
        stage.normalize(self.root)
        old = os.path.join(self.root, "lib/x86_64-linux-gnu")
        self.assertEqual(os.readlink(old), "../usr/lib/x86_64-linux-gnu")
        self.assertTrue(os.path.exists(os.path.join(old, "libc.so.6")))
        self.assertIn("lib/x86_64-linux-gnu", stage.file_list(self.root))

    def test_loader_becomes_a_real_file_at_lib64(self):
        self.put("usr/lib/x86_64-linux-gnu/" + stage.LOADER, b"ELF")
        stage.place_loader(self.root)
        path = os.path.join(self.root, "lib64", stage.LOADER)
        self.assertFalse(os.path.islink(path))
        self.assertEqual(open(path, "rb").read(), b"ELF")

    def test_missing_loader_is_an_error(self):
        with self.assertRaises(ValueError):
            stage.place_loader(self.root)


class FetchTests(unittest.TestCase):
    def test_hash_mismatch_deletes_the_file_and_raises(self):
        with tempfile.TemporaryDirectory() as cache:
            path = os.path.join(cache, "a.deb")
            with open(path, "wb") as handle:
                handle.write(b"payload")
            good = hashlib.sha256(b"payload").hexdigest()
            self.assertEqual(fetch.fetch_verified("pool/a.deb", good, cache), path)
            with self.assertRaises(ValueError):
                fetch.fetch_verified("pool/a.deb", "0" * 64, cache)
            self.assertFalse(os.path.exists(path))


if __name__ == "__main__":
    unittest.main()
