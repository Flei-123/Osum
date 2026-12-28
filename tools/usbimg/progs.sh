# SPDX-License-Identifier: GPL-2.0-only
# Programs of the full (gate) image; sourced by build.sh and tools/stdapps/run.sh. The delivered image is this
# list filtered through tools/pkginv/plan.tsv.
DEFAULT_PROGS="desktop taskbar settings launcher explorer netview \ taskmgr installer dualcli locate edit nedit trashbin sh
env which xargs echo ls cat ps uname date df mkdir rm cp mv \ grep head tail wc find du chmod id whoami install
opk mount umount sync \ touch true false sleep kill sort uniq rmdir tar \ dhcp netd ping log dmesg klog klogd
host ota fsck jsig pollbr reboot shutdown power fas \ glogin lock login passwd su chown idlelock powerd init
svc term shasum noise \ orientbus act settingsd axd sntp accountcli devname edition pdfview open store stored
mediad presentlog sysinfo hwinv hwprofile massren privacy welcome elevate msgbox runbox cliphist xclip charmap
devmgr camera deskicons vplay snip osk apprights wmplug hotkeyd wlanpersist drvctl drvfeed lspci wlanctl backup
recover resetsys oobe screenreader xfx xfxd sysextd lxapp vaultd vaultctl vaultprompt vaultui dialogd zenity
portald calc viewer disks"
