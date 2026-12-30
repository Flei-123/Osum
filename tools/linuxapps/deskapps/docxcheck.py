"""Decode the .docx a guest printed and check that it is a Word document holding the typed text.

usage: docxcheck.py <serial log> <text> <copy of the document>
"""
import base64
import io
import re
import sys
import zipfile

PARAGRAPH_END = re.compile(r"</w:p>")
TAG = re.compile(r"<[^>]+>")


def document_text(data):
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        xml = archive.read("word/document.xml").decode("utf-8")
    return TAG.sub("", PARAGRAPH_END.sub("\n", xml))


def main():
    serial, expected, copy = sys.argv[1:4]
    with open(serial, errors="replace") as log:
        found = re.findall(r"^GUIAPP docx \S+: ([A-Za-z0-9+/=]+)", log.read(), re.M)
    if not found:
        sys.exit("no .docx in the serial log")
    data = base64.b64decode(found[-1])
    with open(copy, "wb") as out:
        out.write(data)
    try:
        text = document_text(data)
    except (zipfile.BadZipFile, KeyError) as error:
        sys.exit(f"not a Word document: {error}")
    if expected not in text:
        sys.exit(f"text missing, document says: {text[:200]!r}")
    print(f"{len(data)} bytes, contains {expected!r}")


if __name__ == "__main__":
    main()
