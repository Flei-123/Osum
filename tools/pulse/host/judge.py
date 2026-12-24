#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""judge.py LOG IODIR: verdict of tools/pulse/host.sh over the client output and the fake mixer's stream logs."""
import glob
import os
import re
import sys

import numpy as np

log = open(sys.argv[1], encoding="utf-8", errors="replace").read()
io = sys.argv[2]


def ck(ok, what):
    print("  %s %s" % ("ok  " if ok else "FAIL", what))


def step(name, rc=0):
    return re.search(r"^STEP %s rc=%d\b" % (name, rc), log, re.M) is not None


def out(name, pattern):
    return any(re.search(pattern, line) for line in log.splitlines() if line.startswith("OUT %s: " % name))


def tone(hz, rate):
    """Frames of the stream logs at `rate` whose 100 ms windows hold `hz` on the left channel."""
    size = rate // 10
    probe = np.exp(-2j * np.pi * hz * np.arange(size) / rate)
    hits = 0
    for path in glob.glob(os.path.join(io, "fake", "stream*-%06d.s16" % rate)):
        left = np.fromfile(path, dtype="<i2")[0::2].astype(np.float64)
        count = len(left) // size
        if count:
            hits += int((np.abs(left[:count * size].reshape(count, size) @ probe) / size > 1200).sum())
    return hits


events = open(os.path.join(io, "fake", "events"), encoding="utf-8").read() if os.path.exists(os.path.join(io, "fake", "events")) else ""
ck(re.search(r"^STEP noserver rc=[1-9]", log, re.M) is not None, "counter-proof: without the server pacat fails")
ck(step("info") and out("info", r"Server Name: pulseaudio") and out("info", r"Default Sink: orientos.output"), "pactl info")
ck(step("sinks") and out("sinks", r"Name: orientos.output"), "sink list parses")
ck(step("sources") and out("sources", r"orientos.microphone"), "source list parses")
ck(step("pacat") and tone(440, 48000) >= 20, "s16 stereo 48 kHz arrives unchanged (%d windows)" % tone(440, 48000))
timed = re.search(r"^TIMED ms=(\d+)", log, re.M)
ms = int(timed.group(1)) if timed else 0
ck(step("timed") and 2900 <= ms <= 4200, "pacat of 3 s drains in real time (%d ms)" % ms)
ck(step("float") and tone(1000, 44100) >= 25, "float32 mono 44.1 kHz converted (%d windows)" % tone(1000, 44100))
ck(step("s24") and tone(2000, 32000) >= 20, "s24 32 kHz converted (%d windows)" % tone(2000, 32000))
ck(step("aplay") and tone(660, 44100) >= 20, "aplay through alsa-pulse (%d windows)" % tone(660, 44100))
ck(step("mpv") and tone(880, 48000) >= 20 and out("mpv", r"pulse"), "mpv --ao=pulse (%d windows)" % tone(880, 48000))
ck(step("sdl") and tone(550, 48000) >= 20 and out("sdl", r"driver=pulseaudio"), "SDL3 program on the pulseaudio driver (%d windows)" % tone(550, 48000))
ck(step("inputs") and out("inputs", r"Sink Input #") and out("inputs", r"media.name"), "sink input list parses")
ck(step("setvol") and re.search(r"^volume \d 1[23]$", events, re.M) is not None, "50 % volume is 12 % linear in the mixer")
ck(step("setmute") and re.search(r"^mute \d 1$", events, re.M) is not None, "sink input mute reaches the mixer")
ck(out("getvol", r"Mute: yes") and out("getvol", r"Volume:.*(49|50|51)%"), "volume and mute read back")
ck(step("sinkvol") and re.search(r"^master 6 0$", events, re.M) is not None, "sink volume sets the master volume")
ck(step("clients") and out("clients", r"application.name = \"pacat\""), "client list shows the program names")
rec = os.path.join(io, "rec.raw")
data = np.fromfile(rec, dtype="<i2") if os.path.exists(rec) else np.zeros(0, dtype="<i2")
peak = int(np.abs(data.astype(np.int32)).max()) if len(data) else 0
ck(len(data) > 8000 and 4000 < peak < 12000, "parec records 16 kHz mono from the microphone (%d samples, peak %d)" % (len(data), peak))
opened = re.findall(r"^open (\d)", events, re.M)
closed = re.findall(r"^close (\d)", events, re.M)
ck(opened and len(opened) == len(closed), "every kernel stream is closed again (%d/%d)" % (len(closed), len(opened)))
ck(re.search(r"^owner \d [1-9]", events, re.M) is not None, "streams are opened with the client's pid")
ck("SERVER alive" in log, "server survived")
