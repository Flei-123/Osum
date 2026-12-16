// SPDX-License-Identifier: GPL-2.0-only
// Fake kernel services that are not the window server: system info, network/battery state, action bus.
// Every answer is a fixed value, so a picture is the same on every run (see ../fixture/README.md).
#include <errno.h>
#include <stddef.h>
#include <stdlib.h>
#include <time.h>

#include "emu.h"

enum {
    SYS_OSUM_SYSINFO = 1002, SYS_OSUM_PSTAT = 1003, SYS_OSUM_NETGET = 1300, SYS_OSUM_NETVGET = 1310, SYS_OSUM_NETMON = 1320,
    SYS_OSUM_KBD = 1703, WIG_GLYPH = 1801, WIG_KERN = 1802, SYS_OSUM_DISPGET = 1810, SYS_OSUM_TIPP = 1843,
    SYS_OSUM_LOCK = 1870, SYS_OSUM_AUDGET = 1850, AX_INFO = 1914, SYS_OSUM_BUS = 1960,
};
enum { NG_READY = 0, NG_IP = 1, NG_MASK = 2, NG_GW = 3, NG_STATE = 8, NG_LINK = 13, NG_SPEED = 14, NG_HEALTH = 20 };
enum { NET_ONLINE = 3 };
enum { I_UPTIME = 1, I_FRAMES_FREE = 2, I_FRAMES_ALL = 3, I_YEAR = 12, I_MONTH, I_DAY, I_HOUR, I_MIN, I_SEC, I_TZMIN, I_MEM_USABLE = 21 };

// The clock every picture shows: Wednesday, 2026-01-14 10:30:00 (UTC+1).
static long sysinfo_field(long which) {
    switch (which) {
    case I_UPTIME: return 3600;
    case I_FRAMES_FREE: return 600000;
    case I_FRAMES_ALL: return 1000000;
    case I_YEAR: return 2026;
    case I_MONTH: return 1;
    case I_DAY: return 14;
    case I_HOUR: return 10;
    case I_MIN: return 30;
    case I_SEC: return 0;
    case I_TZMIN: return 60;
    case I_MEM_USABLE: return 4UL << 30;
    }
    return 0;
}

// OSUMRUN_FAKE_NET=1: the uplink is a Wi-Fi link with a lease (fixture.sh fake=wifi supplies the matching /proc/wlan).
static long netget_field(long which) {
    if (!getenv("OSUMRUN_FAKE_NET")) return 0;
    switch (which) {
    case NG_READY: return 1;
    case NG_IP: return 0xC0A80117;   // 192.168.1.23
    case NG_MASK: return 0xFFFFFF00; // 255.255.255.0
    case NG_GW: return 0xC0A80101;   // 192.168.1.1
    case NG_STATE: return NET_ONLINE;
    case NG_LINK: return 1;
    case NG_SPEED: return 866;
    case NG_HEALTH: return 1;
    }
    return 0;
}

int bus_syscall(long nr, long a0, long a1, long a2, long a3, long a4, long *ret) {
    (void)a1; (void)a2; (void)a3; (void)a4;
    switch (nr) {
    case SYS_OSUM_SYSINFO: *ret = sysinfo_field(a0); return 1;
    case SYS_OSUM_NETGET: *ret = netget_field(a0); return 1;
    case SYS_OSUM_PSTAT: case SYS_OSUM_NETVGET: case SYS_OSUM_NETMON: case SYS_OSUM_KBD:
    case SYS_OSUM_DISPGET: case SYS_OSUM_TIPP: case SYS_OSUM_AUDGET: case SYS_OSUM_LOCK: case AX_INFO:
        *ret = 0;
        return 1;
    case WIG_GLYPH: case WIG_KERN: case SYS_OSUM_BUS:
        *ret = -ENODEV;
        return 1;
    }
    return 0;
}
