# Standby (S3) trial on the HP laptop

One supervised trial, with a person next to the machine. Standby has **not** been proven to work on this
device. One crash that fits the HP's symptom (a page fault on the firmware's wake vector, in the FACS above
the first GiB, from a ring-3 `standby`) was reproduced in QEMU and fixed. That it is the crash the HP hit is
not proven, and nothing after the sleep entry is verified on the hardware.

## Before

1. The machine runs a build that contains `tools/sleeprec` (`cat /proc/s3` shows a `prev_phase` line).
2. After an update: `ota confirm`, so that a reset does not fall back to the previous kernel.
3. Mains power connected, work saved. Note `cat /proc/s3` and `cat /proc/battery`.
4. `ls /var/crash` -- remember the newest number.

## Trial

`standby --rtc 20`

The screen goes dark; the RTC alarm should wake the machine after 20 s.

## Outcomes

| What happens | What to do | What to collect |
|---|---|---|
| It wakes, `standby: back, rc=0` | nothing | `cat /proc/s3`, check keyboard, touchpad, Wi-Fi, screen |
| It reboots by itself | let it boot | `cat /proc/s3` (`prev_phase`, `prev_phase_name`, `prev_panic`), the newest `/var/crash/<n>.txt` |
| Black, fans or LEDs on, no reaction after 3 min | press the power button once; if nothing, hold it 10 s, then switch on | the same as above |
| It does not start again | remove the charger, hold the power button 30 s, reconnect, switch on | the same as above |

The watchdog is paused during the sleep, so a hang does not reset the machine on its own.

A forced power-off may lose the log held in RAM. The phase is kept in CMOS and survives; the report then holds
only the phase.

## Reading the phase (`kernel/pwr/sleepphase.fi`)

| Phase | Meaning if the machine died here |
|---|---|
| 1 park cores | stopping the other cores |
| 2 prepare devices | driver suspend hooks, `_PTS` |
| 3 save state | saving CPU, VGA, keyboard controller |
| 4 entering sleep | asleep, or the firmware never reached our wake vector |
| 5 woke: wake blob | the firmware jumped to us; the way back into long mode failed |
| 6 woke: cpu restored | interrupt controllers, clock |
| 7 platform restored | PCI config space |
| 8 pci restored | from PCI restore to the drivers |
| 9 resume devices | a driver resume hook or `_WAK` |
| 10 restart cores | starting the other cores |
