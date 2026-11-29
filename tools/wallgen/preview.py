#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import sys
from PIL import Image

W, H = 480, 270


def main() -> int:
    raw_path, out_path, cols = sys.argv[1], sys.argv[2], int(sys.argv[3])
    data = open(raw_path, "rb").read()
    frame = W * H * 4
    count = len(data) // frame
    if count == 0:
        print("preview: no frames", file=sys.stderr)
        return 1
    rows = (count + cols - 1) // cols
    sheet = Image.new("RGB", (W * cols, H * rows))
    for i in range(count):
        img = Image.frombytes("RGBA", (W, H), data[i * frame:(i + 1) * frame], "raw", "BGRA")
        sheet.paste(img.convert("RGB"), ((i % cols) * W, (i // cols) * H))
    sheet.save(out_path)
    print(f"preview: {count} wallpapers -> {out_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
