#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import os, re, sys

serial = sys.argv[1]
raw = open(serial, "rb").read().decode("latin1")
raw2 = open(sys.argv[3], "rb").read().decode("latin1") if len(sys.argv) > 3 else None
CTL = re.compile(r"^settings: controls page=(\d+) n=(\d+)$", re.M)
SND = re.compile(r"^settings: sound (\d) v=(\d+) rc=(\d+)", re.M)
RES = re.compile(r"^settings: results n=(\d+) top=(\d+)((?: r\d+=\d+)*)", re.M)
RECT = re.compile(r"settings: rect name=(\w+) ")
SOUND_PAGE = 29


def judge(txt):
    res = []

    def ok(c, m):
        res.append((bool(c), m))

    ctl = [int(m.group(2)) for m in CTL.finditer(txt) if int(m.group(1)) == SOUND_PAGE]
    ok(ctl, "Sound page built (page=29)")
    ok(ctl and max(ctl) == 4, "Sound page has 4 controls with a sound card (%s)" % ctl)
    names = set(RECT.findall(txt))
    for n in ("svol", "smute", "smic", "sclick"):
        ok(n in names, "control rect %s reported" % n)
    snd = [(int(m.group(1)), int(m.group(2)), int(m.group(3))) for m in SND.finditer(txt)]
    vol = [s for s in snd if s[0] == 0]
    mute = [s for s in snd if s[0] == 1]
    mic = [s for s in snd if s[0] == 2]
    clicks = [s for s in snd if s[0] == 3]
    ok(vol and 0 < vol[-1][1] < 100, "volume slider click sets a value between 0 and 100 (%s)" % vol[-1:])
    ok(vol and vol[-1][2] == 0, "volume syscall result 0")
    ok(mute and mute[-1][1] == 1 and mute[-1][2] == 0, "speaker mute on, syscall result 0 (%s)" % mute[-1:])
    ok(mic and mic[-1][1] == 1 and mic[-1][2] == 0, "microphone mute on, syscall result 0 (%s)" % mic[-1:])
    ok(clicks and clicks[-1][1] == 1 and clicks[-1][2] == 0, "click sounds switch on, syscall result 0 (%s)" % clicks[-1:])
    rs = [(int(m.group(1)), int(m.group(2)), m.group(3)) for m in RES.finditer(txt)]
    hit = [r for r in rs if r[0] > 0]
    ok(hit, "search lists results")
    if hit:
        n, top, rest = hit[-1]
        ok(top == SOUND_PAGE, "top result of 'sound' is the Sound page (top=%d)" % top)
        ok(" r0=%d" % SOUND_PAGE in rest, "first row of the result list is the Sound page (%s)" % rest.strip())
        ok(n <= 12, "result list within its cap (%d)" % n)
    ok(not re.search(r"CRASH|EXCEPTION", txt), "no crash lines")
    ok("settings: sound none" not in txt, "no missing-device row when the sound card is present")
    return res


AUDIO_SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "kernel", "drv", "snd", "audio.fi")
CLICKS_DEFAULT_ON = re.compile(r"s\(state, L_CLICKS, 1\)\n\s*s\(state, L_LOCK, 0\)")
CLICKS_DEFAULT_OFF = re.compile(r"s\(state, L_CLICKS, 0\)\n\s*s\(state, L_LOCK, 0\)")


def judge_defaults(src):
    # click sounds are off by default (Windows behaviour): the card init must not switch them on
    return [(bool(CLICKS_DEFAULT_OFF.search(src)) and not CLICKS_DEFAULT_ON.search(src), "click sounds default to off in the audio init")]


def judge_nodev(txt):
    res = []

    def ok(c, m):
        res.append((bool(c), m))

    ctl = [int(m.group(2)) for m in CTL.finditer(txt) if int(m.group(1)) == SOUND_PAGE]
    ok(ctl, "Sound page built without a card (page=29)")
    ok(ctl and max(ctl) == 0, "no volume/mute controls without a card (%s)" % ctl)
    ok(re.search(r"^settings: sound none$", txt, re.M), "the page says that there is no sound device (settings: sound none)")
    ok(not re.search(r"CRASH|EXCEPTION", txt), "no crash lines without a card")
    return res


def main():
    res = judge(raw)
    for c, m in res:
        print("  %s  %s" % ("OK  " if c else "FAIL", m))
    if raw2 is not None:
        print("  -- no sound card")
        res2 = judge_nodev(raw2)
        for c, m in res2:
            print("  %s  %s" % ("OK  " if c else "FAIL", m))
        res += res2
    audio_src = open(AUDIO_SRC, encoding="latin-1").read()
    res += judge_defaults(audio_src)
    print("  %s  %s" % ("OK  " if res[-1][0] else "FAIL", res[-1][1]))
    bad = sum(1 for c, _ in res if not c)
    ok_n = len(res) - bad
    doctored = {
        "no sound lines": "\n".join(l for l in raw.splitlines() if not l.startswith("settings: sound ")),
        "mute result failed": SND.sub(lambda m: "settings: sound %s v=%s rc=1" % (m.group(1), m.group(2)), raw),
        "no results": "\n".join(l for l in raw.splitlines() if not l.startswith("settings: results ")),
        "other top": re.sub(r"(settings: results n=\d+) top=\d+", r"\1 top=3", raw),
        "clicks rc failed": re.sub(r"settings: sound 3 v=(\d+) rc=0", r"settings: sound 3 v=\1 rc=1", raw),
        "no volume rect": re.sub(r"settings: rect name=svol ", "settings: rect name=zzz ", raw),
    }
    if raw2 is not None:
        doctored2 = {
            "no-device line missing": "\n".join(l for l in raw2.splitlines() if l != "settings: sound none"),
            "controls with no card": CTL.sub(lambda m: "settings: controls page=%s n=3" % m.group(1), raw2),
        }
        for name, d in doctored2.items():
            if all(c for c, _ in judge_nodev(d)):
                print("  FAIL  counter-proof not red: %s" % name)
                bad += 1
            else:
                print("  OK    counter-proof red: %s" % name)
                ok_n += 1
    if all(c for c, _ in judge_defaults(audio_src.replace("L_CLICKS, 0)", "L_CLICKS, 1)"))):
        print("  FAIL  counter-proof not red: clicks default on")
        bad += 1
    else:
        print("  OK    counter-proof red: clicks default on")
        ok_n += 1
    for name, d in doctored.items():
        if all(c for c, _ in judge(d)):
            print("  FAIL  counter-proof not red: %s" % name)
            bad += 1
        else:
            print("  OK    counter-proof red: %s" % name)
            ok_n += 1
    print("SETTINGSSOUND: %d passed, %d failed" % (ok_n, bad))
    sys.exit(1 if bad else 0)


main()
