import os
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "lib"))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import apkdb
import mkpkgs

DB = """P:libshared
V:1
p:so:libshared.so.1
F:usr/lib
R:libshared.so.1

P:appa
V:1
D:so:libshared.so.1 libonlya
F:usr/bin
R:appa

P:libonlya
V:1
p:so:libonlya.so

P:appb
V:1
D:so:libshared.so.1
F:usr/bin
R:appb

"""


def main():
    root = tempfile.mkdtemp()
    os.makedirs(os.path.join(root, "lib", "apk", "db"))
    with open(os.path.join(root, apkdb.DB), "w") as handle:
        handle.write(DB)
    packages = apkdb.parse(root)
    assert sorted(apkdb.closure(packages, ["appa"])) == ["appa", "libonlya", "libshared"], apkdb.closure(packages, ["appa"])
    shared, own = mkpkgs.plan(packages, [{"name": "appa"}, {"name": "appb"}])
    assert shared == ["libshared"], shared
    assert sorted(own["appa"]) == ["appa", "libonlya"], own
    assert own["appb"] == ["appb"], own
    assert mkpkgs.extra_files("appa", root, root) == []
    with open(os.path.join(root, "appa.sh"), "w") as handle:
        handle.write('touch "$1/made"; echo made\n')
    assert mkpkgs.extra_files("appa", root, root) == ["made"]
    with open(os.path.join(root, "appb.apks"), "w") as handle:
        handle.write("# loaded at run time\nlibonlya\n")
    _, own = mkpkgs.plan(packages, [{"name": "appb"}], root)
    assert sorted(own["appb"]) == ["appb", "libonlya", "libshared"], own
    with open(os.path.join(root, "appb.apks"), "w") as handle:
        handle.write("absent\n")
    try:
        mkpkgs.plan(packages, [{"name": "appb"}], root)
        raise AssertionError("a missing extra apk was accepted")
    except SystemExit as error:
        assert "absent" in str(error), error
    shared, own = mkpkgs.plan({"musl": {"deps": [], "provides": []}, "solo": {"deps": ["musl"], "provides": []}}, [{"name": "solo"}])
    assert shared == ["musl"] and own["solo"] == ["solo"], (shared, own)
    # Without an INFO file the start menu skips the installed app.
    fields = {"name": "one", "title": "One Note", "summary": "notes", "keys": "one,note", "version": "1.0.0"}
    with tempfile.TemporaryDirectory() as work:
        recipe = open(mkpkgs.write_recipe(work, fields, [], [])).read()
        info = open(os.path.join(work, "INFO")).read()
    assert "datei=INFO " in recipe and "name=One Note\n" in info and "keys=one,note\n" in info, (recipe, info)
    print("9 checks")


main()
