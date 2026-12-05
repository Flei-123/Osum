import argparse
import importlib.util
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dupscan  # noqa: E402
import settingscan  # noqa: E402
import srctree  # noqa: E402

TEST_NAME_RE = re.compile(r"(test|selftest|bench|demo|mutant|probe)", re.I)
PRIVATE_LOCK_RE = re.compile(r"^(?:pub )?fn (lock|unlock|try_?lock)\(", re.M)
REGISTRY_HELPER_FAMILIES = ("string", "number_format", "config_parse", "ring_buffer")


def load_bootword_collector(root):
    path = os.path.join(root, "tools", "bootwords", "gen.py")
    if not os.path.isfile(path):
        return None
    spec = importlib.util.spec_from_file_location("bootwords_gen", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    module.ROOT = os.path.abspath(root)
    return module


def bootword_metrics(root):
    gen = load_bootword_collector(root)
    if gen is None:
        return {"bootwords_total": 0, "bootwords_adhoc": 0}
    words = gen.collect_words()
    registry = {w for w, files in words.items() if any(f.startswith("words_") for f in files)}
    return {"bootwords_total": len(words), "bootwords_adhoc": len(set(words) - registry)}


def count_big_files(root, files):
    return sum(1 for f in files if srctree.line_count(root, f) > srctree.BIG_FILE_LINES)


def size_metrics(root, tree, image):
    return {
        "kernel_image_files_over_400": count_big_files(root, image),
        "tree_files_over_400": count_big_files(root, tree),
        "kernel_image_ui_lines": sum(srctree.line_count(root, f) for f in image
                                     if f.startswith("kernel/ui/")),
        "kernel_image_test_files": sum(1 for f in image if TEST_NAME_RE.search(os.path.basename(f))),
    }


def duplicate_metrics(root, tree, image):
    tree_clusters = dupscan.body_clusters(root, tree)
    image_clusters = dupscan.body_clusters(root, image)
    helpers = dupscan.helper_definitions(root, image)
    private_locks = sum(1 for f in image if not f.startswith("kernel/sync/")
                        and PRIVATE_LOCK_RE.search(srctree.read_text(root, f)))
    return {
        "dup_clusters_tree": len(tree_clusters),
        "dup_lines_tree": dupscan.duplicated_lines(tree_clusters),
        "dup_clusters_kernel_image": len(image_clusters),
        "helper_copies_kernel_image": sum(len(helpers[f]) for f in REGISTRY_HELPER_FAMILIES),
        "private_lock_files_kernel_image": private_locks,
    }


def settings_metrics(root, tree, image):
    users = settingscan.config_users(root, tree)
    image_set = set(image)
    return {
        "settings_multi_store_topics": len(settingscan.multi_store_topics(users)),
        "settings_paths_in_3plus_files": len(settingscan.scattered_paths(users)),
        "kernel_image_etc_readers": len({f for fs in users.values() for f in fs if f in image_set}),
    }


def structure_metrics(root, tree):
    dirs = srctree.source_dirs(f for f in tree if f.startswith(("kernel/", "lib/")))
    missing = [d for d in dirs if not os.path.isfile(os.path.join(root, d, "README.md"))]
    return {"source_dirs_without_readme": len(missing)}


def collect(root):
    tree = [f for f in srctree.tracked_sources(root) if f.startswith(("kernel/", "lib/"))]
    image = srctree.import_closure(root)
    values = {"kernel_image_files": len(image),
              "kernel_image_lines": sum(srctree.line_count(root, f) for f in image)}
    values.update(size_metrics(root, tree, image))
    values.update(duplicate_metrics(root, tree, image))
    values.update(settings_metrics(root, tree, image))
    values.update(bootword_metrics(root))
    values.update(structure_metrics(root, tree))
    return values


def main():
    parser = argparse.ArgumentParser(description="read-only architecture audit metrics")
    parser.add_argument("--root", default=".")
    args = parser.parse_args()
    print(json.dumps(collect(args.root), indent=1, sort_keys=True))


if __name__ == "__main__":
    main()
