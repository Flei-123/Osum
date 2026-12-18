"""UVC cameras from the `uvc:` lines of /proc/usb: every bound camera streamed without errors."""
from kv import as_int, tokens
from registry import group
from report import info, verdict, warn

G = "camera"
COMMAND = "/bin/grep uvc /proc/usb"


def parse(text):
    """`uvc: <vid:pid> key=value ...` lines -> list of dicts (id + tokens)."""
    cams = []
    for line in text.splitlines():
        parts = line.split()
        if len(parts) > 1 and parts[0] == "uvc:":
            cam = tokens(line)
            cam["id"] = parts[1]
            cams.append(cam)
    return cams


@group(G, commands=[COMMAND])
def camera(ctx):
    cams = parse(ctx.text(COMMAND))
    if not cams:
        return [info(G, "UVC camera", "none listed in /proc/usb")]
    out = []
    for cam in cams:
        name = "camera " + cam["id"]
        detail = "step=%s why=%s %s bytes=%s err=%s" % (cam.get("step"), cam.get("why"), cam.get("frame"), cam.get("bytes"), cam.get("err"))
        if cam.get("step") == "streamed":
            out.append(verdict(G, name, as_int(cam.get("why")) == 0 and as_int(cam.get("err")) == 0 and as_int(cam.get("bytes")) > 0, detail))
        else:
            out.append(warn(G, name, "never streamed: " + detail))
    out.append(verdict(G, "at least one camera streamed", any(c.get("step") == "streamed" for c in cams), "%d listed" % len(cams)))
    return out
