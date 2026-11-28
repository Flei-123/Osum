#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
import re
import sys

SOURCE = "kernel/user/instfail.fi"
LOCALES = ("locale/de/messages", "locale/en/messages")


def read_source(path, digit_override):
    text = open(path, encoding="utf-8").read()
    template = re.search(r'static mut KEY_BUF: \[u8; \d+\] = "(installer\.fail\.r00)', text).group(1)
    digit_at = int(re.search(r"const DIGIT_AT: u64 = (\d+)", text).group(1))
    top = int(re.search(r"const R_NEEDS_ROOT: u64 = (\d+)", text).group(1))
    if digit_override is not None:
        digit_at = digit_override
    return template, digit_at, top


def build_key(template, digit_at, reason):
    buf = bytearray(template.encode() + b"\0" * 6)
    buf[digit_at] = 48 + reason // 10
    buf[digit_at + 1] = 48 + reason % 10
    return buf.split(b"\0")[0].decode()


def read_account(path):
    text = open(path, encoding="utf-8").read()
    template = re.search(r'static mut KEY_ACC: \[u8; \d+\] = "(installer\.acct\.f00)', text).group(1)
    digit_at = int(re.search(r"const ACC_DIGIT_AT: u64 = (\d+)", text).group(1))
    top = int(re.search(r"const ACCOUNT_LAST: u64 = (\d+)", text).group(1))
    return template, digit_at, top


def locale_keys(path):
    keys = set()
    for line in open(path, encoding="utf-8"):
        m = re.match(r"(installer\.(?:fail|acct)\.\S+)\s*=", line)
        if m:
            keys.add(m.group(1))
    return keys


def main():
    override = int(sys.argv[1]) if len(sys.argv) > 1 else None
    template, digit_at, top = read_source(SOURCE, override)
    account = read_account(SOURCE)
    missing = 0
    total = 0
    for path in LOCALES:
        keys = locale_keys(path)
        for reason in range(account[2] + 1):
            total += 1
            key = build_key(account[0], account[1], reason)
            if key not in keys:
                missing += 1
                print("MISSING %s: %s" % (path, key))
        for reason in range(top + 1):
            total += 1
            key = build_key(template, digit_at, reason)
            if key not in keys:
                missing += 1
                print("MISSING %s: %s" % (path, key))
    print("FAILKEYS: %d resolved, %d missing" % (total - missing, missing))
    return 1 if missing else 0


sys.exit(main())
