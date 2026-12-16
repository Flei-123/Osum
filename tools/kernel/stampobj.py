#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import re
import sys

ARRAY_PATTERN = r'static mut %s: \[u8; (\d+)\] = "([^"]*)"'


def read_array(source, name):
    match = re.search(ARRAY_PATTERN % re.escape(name), source)
    if not match:
        sys.exit("stampobj: %s not found in version.fi" % name)
    size = int(match.group(1))
    blob = match.group(2).replace("\\0", "\0").encode("utf-8")
    if len(blob) != size:
        sys.exit("stampobj: %s literal has %d bytes, expected %d" % (name, len(blob), size))
    return blob


def swap_blob(data, old, new, label):
    if len(old) != len(new):
        sys.exit("stampobj: %s blob size changed" % label)
    count = data.count(old)
    if count == 0 and old.rstrip(b"\0") in data:
        sys.exit("stampobj: %s placeholder is present but the blob is split" % label)
    return data.replace(old, new), count


def main(argv):
    if len(argv) != 6:
        sys.exit("usage: stampobj.py <object> <version.fi> <placeholder hash> <hash> <placeholder image id> <image id>")
    obj_path, version_path, hash_ph, real_hash, image_ph, real_image = argv
    if len(hash_ph) != len(real_hash):
        sys.exit("stampobj: hash '%s' must have %d characters" % (real_hash, len(hash_ph)))
    with open(version_path, encoding="utf-8") as f:
        source = f.read()
    version_ph = read_array(source, "s_version")
    image_blob_ph = read_array(source, "s_imageid")
    if hash_ph.encode() not in version_ph or not image_blob_ph.startswith(image_ph.encode()):
        sys.exit("stampobj: version.fi does not carry the placeholders")
    version_real = version_ph.replace(hash_ph.encode(), real_hash.encode())
    if not re.fullmatch(r"[A-Za-z0-9._+-]{1,%d}" % (len(image_blob_ph) - 1), real_image):
        sys.exit("IMAGE_ID '%s' invalid (A-Z a-z 0-9 . _ + -, max %d chars)" % (real_image, len(image_blob_ph) - 1))
    image_real = real_image.encode().ljust(len(image_blob_ph), b"\0")
    with open(obj_path, "rb") as f:
        data = f.read()
    data, version_count = swap_blob(data, version_ph, version_real, "version")
    data, image_count = swap_blob(data, image_blob_ph, image_real, "image id")
    if hash_ph.encode() in data or image_ph.encode() in data:
        sys.exit("stampobj: a placeholder survived in %s" % obj_path)
    with open(obj_path, "wb") as f:
        f.write(data)
    print("stampobj: %s version=%d image=%d" % (obj_path, version_count, image_count))


main(sys.argv[1:])
