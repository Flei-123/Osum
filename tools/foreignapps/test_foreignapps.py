# SPDX-License-Identifier: GPL-2.0-only
"""Gate for the foreign-app converter. Run via run.sh (python3 -I)."""
import os
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import fa_appimage
import fa_deb
import fa_plan
import fa_runtime
import fa_safe
import fixtures

LAUNCHER = os.path.join(HERE, "foreignapp.py")  # any file works as the stub 'start' program


class Base(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.dir = self.tmp.name

    def path(self, name):
        return os.path.join(self.dir, name)

    def inspect(self, file, **kw):
        stage = self.path("stage")
        os.makedirs(stage, exist_ok=True)
        return fa_plan.inspect(file, stage, **kw), stage


class DebTests(Base):
    def test_plan_fields(self):
        deb = fixtures.make_deb(self.path("a.deb"))
        plan, _ = self.inspect(deb)
        self.assertTrue(plan["ok"], plan["blocked"])
        self.assertEqual((plan["name"], plan["version"], plan["program"]), ("fixapp", "1.2-3", "usr/bin/fixapp"))
        self.assertEqual(plan["runtimes"], ["runtime-glibc-debian13"])
        self.assertEqual(plan["trust"], "unsigned")
        self.assertIn("GDK_BACKEND=wayland", plan["env"])
        self.assertTrue(plan["icon_file"].endswith("fixapp.svg"))

    def test_unmet_dependency_is_reported(self):
        deb = fixtures.make_deb(self.path("b.deb"), depends="libc6, libtotally-unknown1 (>= 3)")
        plan, _ = self.inspect(deb)
        self.assertFalse(plan["ok"])
        self.assertTrue(any("libtotally-unknown1" in b for b in plan["blocked"]))

    def test_alternative_dependency_satisfied(self):
        deb = fixtures.make_deb(self.path("c.deb"), depends="libnope | libglib2.0-0")
        plan, _ = self.inspect(deb)
        self.assertTrue(plan["ok"], plan["blocked"])

    def test_wrong_architecture_blocked(self):
        plan, _ = self.inspect(fixtures.make_deb(self.path("d.deb"), arch="arm64"))
        self.assertTrue(any("architecture arm64" in b for b in plan["blocked"]))

    def test_file_conflict_and_name_clash(self):
        deb = fixtures.make_deb(self.path("e.deb"))
        plan, _ = self.inspect(deb, installed_files=["usr/bin/fixapp"], installed_names=["fixapp"])
        self.assertEqual(plan["conflicts"], ["usr/bin/fixapp"])
        self.assertEqual(len(plan["blocked"]), 2)

    def test_no_desktop_entry_blocked(self):
        plan, _ = self.inspect(fixtures.make_deb(self.path("f.deb"), desktop=False))
        self.assertTrue(any(".desktop" in b for b in plan["blocked"]))

    def test_path_escape_refused(self):
        src = fixtures.make_deb(self.path("g.deb"))
        evil = self.path("evil.deb")
        fixtures.rewrite_tar_member(src, evil, "./../../etc/owned")
        with self.assertRaises(fa_safe.UnsafeArchive):
            self.inspect(evil)

    def test_truncated_and_garbage_rejected(self):
        deb = fixtures.make_deb(self.path("h.deb"))
        with open(deb, "rb") as handle:
            data = handle.read()
        with open(self.path("trunc.deb"), "wb") as handle:
            handle.write(data[:len(data) // 2])
        with self.assertRaises(fa_deb.DebError):
            self.inspect(self.path("trunc.deb"))
        with open(self.path("junk.bin"), "wb") as handle:
            handle.write(b"not a package at all")
        with self.assertRaises(ValueError):
            self.inspect(self.path("junk.bin"))

    def test_maintainer_script_warned(self):
        plan, _ = self.inspect(fixtures.make_deb(self.path("i.deb"), scripts=("postinst",)))
        self.assertTrue(any("postinst" in w for w in plan["warnings"]))


    def test_hidden_helper_entry_does_not_win(self):
        hidden = "[Desktop Entry]\nName=Fix URL Handler\nExec=fixapp --open-url %U\nNoDisplay=true\n"
        shown = "[Desktop Entry]\nName=Fix\nExec=fixapp %F\n"
        stage = self.path("pick")
        fixtures.write(os.path.join(stage, "usr/share/applications/a.UrlHandler.desktop"), hidden)
        fixtures.write(os.path.join(stage, "usr/share/applications/b.desktop"), shown)
        self.assertEqual(fa_plan.read_desktop(stage, "fixapp")["Name"], "Fix")

    def test_foreign_app_runs_in_a_wayland_session(self):
        plan, _ = self.inspect(fixtures.make_deb(self.path("w.deb")))
        self.assertIn("XDG_SESSION_TYPE=wayland", plan["env"])


class RuntimeRegistryTests(unittest.TestCase):
    def test_every_provided_name_is_in_the_runtime_lock(self):
        """A name the registry promises but the pinned runtime lacks would pass the plan and crash at start."""
        lock = os.path.join(HERE, "runtime", "runtime-glibc-debian13.lock")
        with open(lock, encoding="utf-8") as handle:
            locked = {line.split("\t")[0] for line in handle if not line.startswith("#")}
        provided = fa_runtime.load()["runtime-glibc-debian13"]["provides"]
        missing = sorted(n for n in provided if n not in locked and n + "t64" not in locked)
        self.assertEqual(missing, [])


class AppImageTests(Base):
    def test_plan_relocates_into_own_folder(self):
        plan, stage = self.inspect(fixtures.make_appimage(self.path("Hello.AppImage")))
        self.assertTrue(plan["ok"], plan["blocked"])
        self.assertEqual(plan["program"], "opt/foreign/hello/AppRun")
        self.assertTrue(all(f.startswith("opt/foreign/hello/") for f in plan["files"]))
        self.assertEqual(plan["mimes"], ["text/x-fixture"])

    def image_bytes(self, name):
        with open(fixtures.make_appimage(self.path(name)), "rb") as handle:
            return bytearray(handle.read())

    def test_plain_elf_and_missing_marker_rejected(self):
        with open("/bin/true", "rb") as handle:
            with self.assertRaises(fa_appimage.AppImageError):
                fa_appimage.squashfs_offset(handle.read())
        blob = self.image_bytes("x.AppImage")
        blob[8:11] = b"\0\0\0"
        with self.assertRaises(fa_appimage.AppImageError):
            fa_appimage.squashfs_offset(bytes(blob))

    def test_corrupt_squashfs_magic_rejected(self):
        blob = self.image_bytes("y.AppImage")
        offset = fa_appimage.squashfs_offset(bytes(blob))
        blob[offset:offset + 4] = b"XXXX"
        with self.assertRaises(fa_appimage.AppImageError):
            fa_appimage.squashfs_offset(bytes(blob))


class RuntimeTests(unittest.TestCase):
    def test_registry_names(self):
        runtimes = fa_runtime.load()
        self.assertIn("runtime-glibc-debian13", runtimes)
        self.assertIn("runtime-wine", runtimes)

    def test_resolve(self):
        needed, unmet = fa_runtime.resolve([[("libc6", "")], [("zzz", "")]], fa_runtime.load())
        self.assertEqual((needed, unmet), (["runtime-glibc-debian13"], ["zzz"]))


class ConvertTests(Base):
    def convert(self, file, extra=()):
        out = self.path("out")
        run = subprocess.run([sys.executable, "-I", os.path.join(HERE, "foreignapp.py"), "convert", file,
                              "--out", out, "--launcher", LAUNCHER, *extra], capture_output=True, text=True)
        return run, out

    def test_deb_package_layout(self):
        run, out = self.convert(fixtures.make_deb(self.path("j.deb")))
        self.assertEqual(run.returncode, 0, run.stderr)
        opk = [f for f in os.listdir(out) if f.endswith(".opk")]
        self.assertEqual(len(opk), 1)
        with open(os.path.join(out, opk[0]), "rb") as handle:
            blob = handle.read()
        for needle in (b"deps=runtime-glibc-debian13", b"needs=runtime-glibc-debian13", b"lx.files", b"lx.app", b"origin.meta", b"store.meta", b"trust=unsigned"):
            self.assertIn(needle, blob, needle)

    def test_blocked_plan_builds_nothing(self):
        run, out = self.convert(fixtures.make_deb(self.path("k.deb"), depends="libnope"))
        self.assertEqual(run.returncode, 1)
        self.assertFalse(os.path.exists(out))

    def test_appimage_package_layout(self):
        run, out = self.convert(fixtures.make_appimage(self.path("Hello.AppImage")))
        self.assertEqual(run.returncode, 0, run.stderr)
        self.assertTrue(any(f.endswith(".opk") for f in os.listdir(out)))


if __name__ == "__main__":
    unittest.main(verbosity=1)
