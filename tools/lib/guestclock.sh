# SPDX-License-Identifier: GPL-2.0-only
# The clock of a test machine, in one place: the zone the product image ships
# (CET/CEST with the EU rule) and a hardware clock that holds LOCAL time, the
# way the kernel reads it without `rtcutc`. A fixed `tz=60 tzrule=eu` over QEMU's UTC
# clock put every file of the image two hours beside the clock on the taskbar.

GUEST_TZ="tz=60 tzrule=eu"
GUEST_ZONE=Europe/Vienna
# A later `-rtc base=...` on the same command line wins (runs with a fixed date).
GUEST_RTC=(-rtc base=localtime)

guest_time_conf() {   # <file>
    printf '# /etc/time.conf\noffset=60\nrule=eu\n' > "$1"
}
