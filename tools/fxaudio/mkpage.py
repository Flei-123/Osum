#!/usr/bin/env python3
"""mkpage.py <opus.webm> <aac.mp4> <out.html>: a self-contained page that plays both clips through MediaSource,
one after the other, the way a video site feeds its player. Progress goes to stdout via dump()."""
import base64
import sys

PAGE = """<!doctype html><audio id="a"></audio><script>
var clips = [["opus", 'audio/webm; codecs="opus"', "%s"], ["aac", 'audio/mp4; codecs="mp4a.40.2"', "%s"]];
var a = document.getElementById("a"), current = "";
a.onerror = function () { dump("FXA error " + current + " " + (a.error && a.error.message) + "\\n"); };
function play(index) {
  if (index >= clips.length) { return; }
  current = clips[index][0];
  dump("FXA supported " + current + " " + MediaSource.isTypeSupported(clips[index][1]) + "\\n");
  var source = new MediaSource();
  source.addEventListener("sourceopen", function () {
    var buffer = source.addSourceBuffer(clips[index][1]);
    buffer.addEventListener("updateend", function () { source.endOfStream(); });
    buffer.appendBuffer(Uint8Array.from(atob(clips[index][2]), function (c) { return c.charCodeAt(0); }));
  }, { once: true });
  a.onended = function () { dump("FXA ended " + current + " " + a.currentTime + "\\n"); play(index + 1); };
  a.src = URL.createObjectURL(source);
  a.play().catch(function (e) { dump("FXA play failed " + current + " " + e + "\\n"); });
}
setInterval(function () { dump("FXA tick " + current + " " + a.currentTime.toFixed(1) + "\\n"); }, 3000);
play(0);
</script>
"""


def encoded(path):
    with open(path, "rb") as clip:
        return base64.b64encode(clip.read()).decode("ascii")


def main(opus, aac, out):
    with open(out, "w", encoding="ascii") as page:
        page.write(PAGE % (encoded(opus), encoded(aac)))


main(*sys.argv[1:4])
