#!/usr/bin/env python3
"""Command line of tools/devpush/push.sh: push one built program to a device, or roll it back."""

import argparse
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "qa", "hw_walk"))

import pushflow  # noqa: E402
from bridge import Bridge  # noqa: E402
from device import BridgeDevice, DeviceError  # noqa: E402


def connect(wanted):
    bridge = Bridge(device=wanted)
    online = bridge.online_devices()
    if wanted:
        if wanted not in online:
            raise DeviceError("device %s is not connected" % wanted)
    elif len(online) == 1:
        bridge.device = online[0]
    else:
        raise DeviceError("name the device with --device or DEVPUSH_DEVICE, connected: %s" % (", ".join(online) or "none"))
    return BridgeDevice(bridge)


def main(argv=None):
    parser = argparse.ArgumentParser(prog="push.sh", description=__doc__)
    parser.add_argument("program")
    parser.add_argument("--binary", help="built program (push.sh passes it)")
    parser.add_argument("--rollback", action="store_true", help="put the previous version back")
    parser.add_argument("--device", default=os.environ.get("DEVPUSH_DEVICE", ""))
    args = parser.parse_args(argv)
    started = time.time()
    try:
        device = connect(args.device)
        if args.rollback:
            pushflow.rollback(device, args.program)
        else:
            with open(args.binary, "rb") as handle:
                pushflow.push(device, args.program, handle.read())
    except (DeviceError, OSError, RuntimeError) as error:
        print("push failed: %s" % error, file=sys.stderr)
        return 1
    print("done in %.0f s" % (time.time() - started))
    return 0


if __name__ == "__main__":
    sys.exit(main())
