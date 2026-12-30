#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Judges the commands leave.fi prints: the order and the bytes Linux 6.12 iwlmvm sends for the same event."""
import struct
import subprocess
import sys

MAC = bytes([2, 0, 0, 0, 1, 0])
AP_A = bytes([2, 0, 0, 0, 0, 0xA])
AP_B = bytes([2, 0, 0, 0, 0, 0xB])
NO_AP = bytes(6)
ADD_STA, REMOVE_STA, SCD_QUEUE_CFG, TXPATH_FLUSH = 0x18, 0x19, 0x1D, 0x1E
MAC_CONTEXT, TIME_EVENT, TIME_QUOTA = 0x28, 0x29, 0x2C
DATA_QUEUE = 4
DRAIN_FLOW = 0x1000
INVALID = 0xFFFFFFFF
FIRST_UID = 0x1001

passed = failed = 0


def ok(cond, text, detail=""):
    global passed, failed
    if cond:
        passed += 1
        print("  OK    " + text)
    else:
        failed += 1
        print("  FAIL  " + text + (": " + detail if detail else ""))


def scenarios(out):
    """mark name -> ([(command id, payload)], [return codes])"""
    found, cur = {}, None
    for line in out.splitlines():
        word, _, rest = line.partition(" ")
        if word == "mark":
            cur = found.setdefault(rest, ([], []))
        elif word == "cmd" and cur is not None:
            raw = bytes(int(v) for v in rest.split())
            cur[0].append((raw[0], raw[4:]))
        elif word == "rc" and cur is not None:
            cur[1].append(int(rest))
        elif word != "cmd":
            ok(False, "the harness ran", line)
    return found


# Every expected command is written down from the Linux structures (fw/api/{sta,tx,mac,binding,time-event}.h).
def drain(on):
    return ADD_STA, struct.pack("<BxHI6xHB3xII", 1, 0, 0, 0, 0, DRAIN_FLOW if on else 0, DRAIN_FLOW) + bytes(16)


FLUSH = (TXPATH_FLUSH, struct.pack("<IHH", 1 << DATA_QUEUE, 2, 0))
QUEUE_OFF = (SCD_QUEUE_CFG, struct.pack("<BBBBBBBBHH", 0, 0, 8, DATA_QUEUE, 0, 0, 1, 64, 0, 0))
STATION_OFF = (REMOVE_STA, bytes(4))
QUOTA_OFF = (TIME_QUOTA, struct.pack("<III", INVALID, 0, 0) * 4)


def time_event_off(uid):
    return TIME_EVENT, struct.pack("<III", 0, 3, uid) + bytes(24)


TIME_EVENT_ON = (TIME_EVENT, struct.pack("<IIIIIIIIBBH", 0, 1, 0, 0, 500, 0, 1, 800, 1, 0, 0x803))


def mac_context(bssid):
    """Not associated, with this BSSID; only the fields that matter here are compared."""
    return MAC_CONTEXT, bssid


def matches(got, want):
    if got[0] != want[0]:
        return False
    if got[0] != MAC_CONTEXT:
        return got[1] == want[1]
    p = got[1]
    action, node, bssid, associated = p[4:8], p[16:22], p[24:30], p[100:104]
    return action == struct.pack("<I", 2) and node == MAC and bssid == want[1] and associated == bytes(4)


def show(cmds):
    return " ".join("%02x" % c[0] for c in cmds) or "nothing"


def expect(found, name, want, text, rcs=(0,)):
    cmds, got_rcs = found.get(name, ([], []))
    fits = len(cmds) == len(want) and all(matches(g, w) for g, w in zip(cmds, want))
    wrong = [w[0] for g, w in zip(cmds, want) if not matches(g, w)]
    detail = "sent %s, wanted %s%s" % (show(cmds), show(want), ", differs in %02x" % wrong[0] if wrong else "")
    ok(fits, "%s: %s" % (name, text), detail)
    ok(got_rcs == list(rcs), "%s: returns %s" % (name, list(rcs)), str(got_rcs))


CLOSE_QUEUE = [drain(True), FLUSH, drain(False), QUEUE_OFF]


def leave_associated(bssid):
    return [mac_context(bssid), STATION_OFF, QUOTA_OFF, mac_context(NO_AP)]


LEAVE_UNASSOCIATED = [STATION_OFF, mac_context(NO_AP)]


def check_leave(found):
    print("== leaving an access point ==")
    uid = FIRST_UID
    expect(found, "unassociated", [time_event_off(uid)] + CLOSE_QUEUE + LEAVE_UNASSOCIATED,
           "air time ends, queue emptied and closed, station gone, BSSID cleared")
    expect(found, "associated", [time_event_off(uid + 1)] + CLOSE_QUEUE + leave_associated(AP_A),
           "disassociated with the old BSSID before the station goes, then no quota and no BSSID")
    expect(found, "again", [], "nothing to do twice", rcs=(0, 0))
    replaced, _ = found.get("replaced", ([], []))
    first_leave = [time_event_off(uid + 2)] + CLOSE_QUEUE + leave_associated(AP_A)
    head = replaced[:len(first_leave)]
    ok(len(head) == len(first_leave) and all(matches(g, w) for g, w in zip(head, first_leave)),
       "replaced: a new access point first leaves the old one", show(replaced))
    rest = replaced[len(first_leave):]
    ok([c[0] for c in rest[:4]] == [SCD_QUEUE_CFG, ADD_STA, MAC_CONTEXT, TIME_EVENT] and matches(rest[2], mac_context(AP_B)),
       "replaced: then queue, station, BSSID and air time of the new one", show(rest))
    expect(found, "unassociated-shared", [time_event_off(uid + 5)] + LEAVE_UNASSOCIATED,
           "firmware without own queues: no queue to close")
    expect(found, "associated-shared", [time_event_off(uid + 6)] + leave_associated(AP_A),
           "firmware without own queues: same order for the rest")
    expect(found, "transport-fails", [time_event_off(uid + 4), drain(True), FLUSH],
           "stops at the first command that fails", rcs=(-70,))
    expect(found, "after-failure", [], "the state is reset all the same")


def check_session(found):
    print("== session protection ==")
    uid = FIRST_UID
    expect(found, "fresh", [], "a running event with enough time stays")
    expect(found, "second-try", [time_event_off(uid), TIME_EVENT_ON], "a second after the first frame it is replaced")
    expect(found, "enough-left", [], "the start notification moves the end")
    expect(found, "too-little-left", [time_event_off(uid + 1), TIME_EVENT_ON], "less than 400 TU left: replaced")
    expect(found, "foreign-end", [], "the end of another event changes nothing")
    expect(found, "ended", [TIME_EVENT_ON], "an event that ended is not removed, only replaced")
    expect(found, "not-scheduled", [TIME_EVENT_ON], "an event the firmware could not schedule counts as ended")
    expect(found, "running-leave", [time_event_off(uid + 4)] + CLOSE_QUEUE + LEAVE_UNASSOCIATED,
           "a running event goes first when leaving")


run = subprocess.run([sys.argv[1]], stdout=subprocess.PIPE, timeout=30)
ok(run.returncode == 0, "the harness ran to its end", "exit %d" % run.returncode)
result = scenarios(run.stdout.decode())
check_leave(result)
check_session(result)
print("RESULT pass=%d fail=%d" % (passed, failed))
sys.exit(1 if failed else 0)
