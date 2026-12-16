#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# tools/exptransfer/check.py -- Serial + screenshot pixel assertions for the transfer dialog gate.
import os
import re
import sys


def load_ppm(path):
    data = open(path, "rb").read()
    assert data[:2] == b"P6", f"not P6 PPM: {path}"
    i = 2
    tokens = []
    while len(tokens) < 3:
        while i < len(data) and data[i] in b" \t\r\n":
            i += 1
        if data[i] == ord("#"):
            while i < len(data) and data[i] != ord("\n"):
                i += 1
            continue
        j = i
        while j < len(data) and data[j] not in b" \t\r\n":
            j += 1
        tokens.append(int(data[i:j]))
        i = j
    while i < len(data) and data[i] in b" \t\r\n":
        i += 1
    w, h, _maxv = tokens
    return w, h, data[i:]


def save_png(ppm_path, png_path):
    try:
        from PIL import Image
        Image.open(ppm_path).save(png_path)
    except Exception:
        pass


def region_stats(w, h, rgb, x0, y0, rw, rh):
    x0 = max(0, min(w - 1, int(x0)))
    y0 = max(0, min(h - 1, int(y0)))
    x1 = max(x0 + 1, min(w, int(x0 + rw)))
    y1 = max(y0 + 1, min(h, int(y0 + rh)))
    green_px = 0
    amber_px = 0
    luma_sum = 0
    total = 0
    for y in range(y0, y1):
        row_off = y * w * 3
        for x in range(x0, x1):
            off = row_off + x * 3
            r, g, b = rgb[off], rgb[off + 1], rgb[off + 2]
            luma_sum += (r * 299 + g * 587 + b * 114) // 1000
            total += 1
            if g > r + 25 and g > b + 20:
                green_px += 1
            if r > b + 40 and g > b + 15 and r >= g - 15:
                amber_px += 1
    return total, green_px, amber_px, (luma_sum / total if total else 0.0)


def parse_serial(path):
    txt = open(path, "rb").read().decode("latin-1")
    opens = [tuple(int(x) for x in m.groups())
             for m in re.finditer(r"explorer: xfer open x=(\d+) y=(\d+) w=(\d+) h=(\d+)", txt)]
    geoms = {}
    for m in re.finditer(r"explorer: xfer geom key=(\d+) x=(\d+) y=(\d+) w=(\d+) h=(\d+)", txt):
        k, x, y, w, h = (int(v) for v in m.groups())
        geoms[k] = (x, y, w, h)
    acts = [tuple(int(x) for x in m.groups())
            for m in re.finditer(r"explorer: xfer act slot=(\d+) key=(\d+) st=(\d+)", txt)]
    dones = [tuple(int(x) for x in m.groups())
             for m in re.finditer(r"explorer: xfer done items=(\d+) rc=(\d+)", txt)]
    return txt, opens, geoms, acts, dones


def verdict(name, cond, note=""):
    print(f"CHECK {name} {'ok' if cond else 'fail'} {note}")


def check_visual(case_name, out_dir, mode, expect_tone, expect_acts, png_dir):
    serial = os.path.join(out_dir, "serial.txt")
    txt, opens, geoms, acts, _dones = parse_serial(serial)
    verdict(f"{case_name}_open", len(opens) >= 1, str(opens[:2]))
    verdict(f"{case_name}_geoms", all(k in geoms for k in (530, 540, 550, 570)), str(sorted(geoms.keys())))

    if opens and 550 in geoms:
        wx, wy, ww, wh = opens[0]
        gx, gy, gw, gh = geoms[550]
        # Verify pause (530) and cancel (540) buttons do not overlap each other or the graph (550).
        if 530 in geoms and 540 in geoms:
            px, py, pw, ph = geoms[530]
            cx, cy, cw, ch = geoms[540]
            no_ov = (px + pw <= cx + 2) and (py + ph <= gy + 4) and (gx + gw <= ww + 2)
            verdict(f"{case_name}_layout_no_overlap", no_ov, f"p={geoms[530]} c={geoms[540]} g={geoms[550]} w={ww}")

        ppm = os.path.join(out_dir, "01-shot.ppm")
        if os.path.isfile(ppm):
            iw, ih, rgb = load_ppm(ppm)
            # Sample inside the graph box (window origin + graph rect, slight inset to avoid border).
            tot, grn, amb, _gluma = region_stats(iw, ih, rgb, wx + gx + 4, wy + gy + 4, max(4, gw - 8), max(4, gh - 8))
            if expect_tone == "green":
                verdict(f"{case_name}_graph_green", grn > tot * 0.12, f"green={grn}/{tot}")
            elif expect_tone == "amber":
                verdict(f"{case_name}_graph_paused_tone", amb > tot * 0.10, f"amber={amb}/{tot}")

            # Sample window background near top-left body padding to verify light vs dark surface.
            _, _, _, bg_luma = region_stats(iw, ih, rgb, wx + 4, wy + max(40, gy - 12), 10, 10)
            if mode == "light":
                verdict(f"{case_name}_theme_light", bg_luma > 180.0, f"luma={bg_luma:.1f}")
            else:
                verdict(f"{case_name}_theme_dark", bg_luma < 90.0, f"luma={bg_luma:.1f}")

            if png_dir:
                os.makedirs(png_dir, exist_ok=True)
                for fn in sorted(os.listdir(out_dir)):
                    if fn.endswith(".ppm"):
                        save_png(os.path.join(out_dir, fn), os.path.join(png_dir, f"{case_name}_{fn[:-4]}.png"))

    if expect_acts:
        verdict(f"{case_name}_interactive_acts", len(acts) >= expect_acts, str(acts))


def check_real_copy(out_dir):
    serial = os.path.join(out_dir, "serial.txt")
    txt, _opens, _geoms, _acts, dones = parse_serial(serial)
    copied_ok = "COPY_VERIFY_OK" in txt
    verdict("real_copy_done", len(dones) >= 1 and dones[0][1] == 0 and dones[0][0] >= 1, str(dones))
    verdict("real_copy_files_verified", copied_ok, "")


def main():
    kind = sys.argv[1]
    if kind == "visual":
        case_name, out_dir, mode, tone, exp_acts = sys.argv[2:7]
        png_dir = sys.argv[7] if len(sys.argv) > 7 else ""
        check_visual(case_name, out_dir, mode, tone, int(exp_acts), png_dir)
    elif kind == "real":
        check_real_copy(sys.argv[2])
    else:
        sys.exit(f"unknown mode: {kind}")


main()
