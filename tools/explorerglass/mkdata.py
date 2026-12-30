"""The files of the design pictures: folders, sizes, times and the USB stick.

mkdata.py OUT writes the host files, OUT/specs (one mkfs argument per line) and OUT/stick.img."""
import datetime
import struct
import subprocess
import sys
import zoneinfo
from pathlib import Path

HOME = "/users/tester"
ZONE = zoneinfo.ZoneInfo("Europe/Vienna")
KB = 1024
COUNTS = {"Desktop": 12, "Downloads": 48, "Pictures": 1204, "Music": 310, "Videos": 27}
FOLDERS = {"Angebote": "22.12.2026 14:08", "Schule": "19.12.2026 08:31",
           "Verträge": "02.12.2026 17:45", "XoffiOS": "25.12.2026 15:12"}
# The image has no room for the large files of the design: 8,1 MB, 1,4 GB, 4,2 MB and 303 MB carry the same digits in KB.
DOCUMENTS = {"Budget 2027.xlsx": (180 * KB, "25.12.2026 16:40"), "Handbuch.pdf": (8300, "30.11.2026 12:00"),
             "Lebenslauf.docx": (52 * KB, "11.12.2026 09:20"), "Notizen.txt": (2 * KB, "24.12.2026 22:03"),
             "Rechnung Dezember.pdf": (93 * KB, "25.12.2026 18:12"), "Sicherung.zip": (1434, "20.12.2026 23:10")}
OTHERS = {"Pictures/Gosausee.png": (4301, "24.12.2026 21:05"), "Videos/xoffios-vision.mp4": (303 * KB, "24.12.2026 15:12")}
# Made by the system at the first login (knownfolders.ensure_all), they count as well.
SYSTEM_FOLDERS = {"Pictures": 2}
RECENT = ["Documents/Rechnung Dezember.pdf", "Documents/Budget 2027.xlsx", "Pictures/Gosausee.png", "Videos/xoffios-vision.mp4"]

SECTOR, CLUSTER = 512, 32 * KB
STICK_BYTES, STICK_USED = 32 * 1000 ** 3, 20 * 1000 ** 3
PART_START = 2048
FAT32_LBA = 0x0C


def seconds(when):
    return int(datetime.datetime.strptime(when, "%d.%m.%Y %H:%M").replace(tzinfo=ZONE).timestamp())


def invoice(size):
    """A PDF of the size of the paper in the design, with its lines."""
    draw = ["0.784 0.831 0.906 rg"]
    boxes = [(18, 53, 174), (18, 67, 174), (18, 81, 104)]
    for middle in (99, 117, 135):
        boxes += [(18, middle, 76), (161, middle, 31)]
    draw += [f"{x} {296 - middle - 2.5} {width} 5 re f" for x, middle, width in boxes]
    draw += ["0.071 0.584 0.847 rg 133 127.5 59 9 re f",
             "0.11 0.165 0.267 rg BT /F1 16 Tf 18 259 Td (Rechnung) Tj ET"]
    stream = "\n".join(draw).encode()
    objects = [b"<< /Type /Catalog /Pages 2 0 R >>", b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
               b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 210 296] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>",
               b"<< /Length %d >>\nstream\n%s\nendstream" % (len(stream), stream),
               b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>"]
    out, places = b"%PDF-1.4\n", []
    for number, body in enumerate(objects, 1):
        places.append(len(out))
        out += b"%d 0 obj\n%s\nendobj\n" % (number, body)
    tail = b"xref\n0 6\n0000000000 65535 f \n" + b"".join(b"%010d 00000 n \n" % place for place in places)
    end = b"trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n"
    out += b"%" + b"." * (size - len(out) - len(tail) - len(end) - 8) + b"\n"
    return out + tail + end % len(out)


def write_at(image, place, data):
    image.seek(place)
    image.write(data)


def stick(path):
    """A sparse FAT32 stick, 20 of its 32 GB taken in the allocation table."""
    sectors = STICK_BYTES // SECTOR - PART_START
    with open(path, "wb") as image:
        write_at(image, STICK_BYTES - 1, b"\0")
        # sfdisk would flush every disk of the build server.
        write_at(image, 446, struct.pack("<B3sB3sII", 0, b"\xfe\xff\xff", FAT32_LBA, b"\xfe\xff\xff", PART_START, sectors))
        write_at(image, 510, b"\x55\xaa")
    subprocess.run(["mkfs.fat", "-F32", "-s", str(CLUSTER // SECTOR), "-n", "USB-Stick", "--offset", str(PART_START),
                    path, str(sectors // 2)], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    base = PART_START * SECTOR
    with open(path, "r+b") as image:
        image.seek(base)
        boot = image.read(SECTOR)
        reserved, fats = struct.unpack_from("<HB", boot, 14)
        fat_sectors = struct.unpack_from("<I", boot, 36)[0]
        taken = STICK_USED // CLUSTER
        for copy in range(fats):
            write_at(image, base + (reserved + copy * fat_sectors) * SECTOR + 3 * 4, struct.pack("<I", 0x0FFFFFFF) * taken)
        clusters = (sectors - reserved - fats * fat_sectors) * SECTOR // CLUSTER
        write_at(image, base + SECTOR + 488, struct.pack("<II", clusters - taken - 1, taken + 3))


def main():
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    specs = ["/proc/", "/medien/", "/var/", f"{HOME}/config/recent/"] + [f"{HOME}/{name}/" for name in ["Documents", *COUNTS]]
    specs += [f"{HOME}/Documents/{name}/@0755:::{seconds(when)}" for name, when in FOLDERS.items()]
    files = {f"Documents/{name}": facts for name, facts in DOCUMENTS.items()} | OTHERS
    for name, (size, when) in files.items():
        host = out / Path(name).name
        host.write_bytes(invoice(size) if "Rechnung" in name else b"x" * size)
        specs.append(f"{HOME}/{name}={host}@0644:::{seconds(when)}")
    for folder, count in COUNTS.items():
        have = sum(name.startswith(folder) for name in OTHERS) + SYSTEM_FOLDERS.get(folder, 0)
        specs += [f"{HOME}/{folder}/{n:04d}/" for n in range(count - have)]
    recent = out / "recent.list"
    recent.write_text("".join(f"{HOME}/{name}\n" for name in RECENT))
    specs.append(f"{HOME}/config/recent/explorer-files.list={recent}@0644")
    (out / "specs").write_text("\n".join(specs) + "\n")
    stick(str(out / "stick.img"))


main()
