// SPDX-License-Identifier: GPL-2.0-only
// The device model seen by real Linux libraries: libudev (enumeration, monitor) and SDL2 (gamepad) against
// uinput, plus who may open which input node. Prints "T devices.<check> PASS|FAIL <detail>".
// The host has no -dev packages for both libraries, so the few functions used are declared here.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/hidraw.h>
#include <linux/input.h>
#include <linux/uinput.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

struct udev;
struct udev_enumerate;
struct udev_list_entry;
struct udev_device;
struct udev_monitor;
struct udev *udev_new(void);
struct udev_enumerate *udev_enumerate_new(struct udev *);
int udev_enumerate_add_match_subsystem(struct udev_enumerate *, const char *);
int udev_enumerate_scan_devices(struct udev_enumerate *);
struct udev_list_entry *udev_enumerate_get_list_entry(struct udev_enumerate *);
struct udev_list_entry *udev_list_entry_get_next(struct udev_list_entry *);
const char *udev_list_entry_get_name(struct udev_list_entry *);
struct udev_enumerate *udev_enumerate_unref(struct udev_enumerate *);
struct udev_device *udev_device_new_from_syspath(struct udev *, const char *);
struct udev_device *udev_device_unref(struct udev_device *);
const char *udev_device_get_property_value(struct udev_device *, const char *);
const char *udev_device_get_devnode(struct udev_device *);
const char *udev_device_get_subsystem(struct udev_device *);
const char *udev_device_get_action(struct udev_device *);
const char *udev_device_get_sysname(struct udev_device *);
const char *udev_device_get_sysattr_value(struct udev_device *, const char *);
dev_t udev_device_get_devnum(struct udev_device *);
struct udev_device *udev_device_get_parent_with_subsystem_devtype(struct udev_device *, const char *, const char *);
struct udev_monitor *udev_monitor_new_from_netlink(struct udev *, const char *);
int udev_monitor_filter_add_match_subsystem_devtype(struct udev_monitor *, const char *, const char *);
int udev_monitor_enable_receiving(struct udev_monitor *);
int udev_monitor_get_fd(struct udev_monitor *);
struct udev_device *udev_monitor_receive_device(struct udev_monitor *);

typedef struct SDL_Joystick SDL_Joystick;
int SDL_Init(uint32_t);
int SDL_SetHint(const char *, const char *);
const char *SDL_GetError(void);
int SDL_NumJoysticks(void);
SDL_Joystick *SDL_JoystickOpen(int);
const char *SDL_JoystickName(SDL_Joystick *);
int SDL_JoystickNumButtons(SDL_Joystick *);
int SDL_JoystickNumAxes(SDL_Joystick *);
uint8_t SDL_JoystickGetButton(SDL_Joystick *, int);
int16_t SDL_JoystickGetAxis(SDL_Joystick *, int);
void SDL_PumpEvents(void);
void SDL_Quit(void);
#define SDL_INIT_JOYSTICK 0x200u

#define SYS_OSUM_ORIGIN 1990
#define ORIGIN_SET 1
#define PAD_NAME "OrientOS test pad"
#define APP_LABEL "app:padtest"
#define QEMU_TABLET_VENDOR 0x0627

static void report(const char *check, int ok, const char *fmt, const char *detail) {
    printf("T devices.%s %s ", check, ok ? "PASS" : "FAIL");
    printf(fmt, detail ? detail : "-");
    printf("\n");
    fflush(stdout);
}

static void check(const char *name, int ok, const char *detail) { report(name, ok, "%s", detail); }

static const char *nz(const char *s) { return s ? s : "(null)"; }

// The first device of a subsystem whose sysname starts with `prefix` (caller unrefs).
static struct udev_device *find(struct udev *u, const char *subsys, const char *prefix, int *count) {
    struct udev_enumerate *e = udev_enumerate_new(u);
    struct udev_device *hit = NULL;
    int n = 0;
    udev_enumerate_add_match_subsystem(e, subsys);
    udev_enumerate_scan_devices(e);
    for (struct udev_list_entry *l = udev_enumerate_get_list_entry(e); l; l = udev_list_entry_get_next(l)) {
        struct udev_device *d = udev_device_new_from_syspath(u, udev_list_entry_get_name(l));
        if (!d) continue;
        n++;
        if (!hit && strncmp(udev_device_get_sysname(d), prefix, strlen(prefix)) == 0) hit = d;
        else udev_device_unref(d);
    }
    udev_enumerate_unref(e);
    if (count) *count = n;
    return hit;
}

static int node_matches(struct udev_device *d, mode_t type) {
    const char *node = d ? udev_device_get_devnode(d) : NULL;
    struct stat st;
    return node && stat(node, &st) == 0 && (st.st_mode & S_IFMT) == type && st.st_rdev == udev_device_get_devnum(d);
}

static void enumeration(struct udev *u) {
    struct udev_device *d;
    int n = 0;
    d = find(u, "input", "event", &n);
    check("enum_input_keyboard", d && node_matches(d, S_IFCHR) && udev_device_get_property_value(d, "ID_INPUT_KEYBOARD"),
          d ? nz(udev_device_get_devnode(d)) : "no event node");
    d = find(u, "net", "lo", &n);
    check("enum_net", d != NULL, d ? udev_device_get_sysname(d) : "no lo");
    d = find(u, "pci", "0000:", &n);
    check("enum_pci", d && udev_device_get_property_value(d, "PCI_ID"), d ? nz(udev_device_get_property_value(d, "PCI_ID")) : "none");
    d = find(u, "drm", "card0", &n);
    check("enum_drm", d && udev_device_get_devnode(d), d ? nz(udev_device_get_devnode(d)) : "no card0");
    d = find(u, "block", "hda", &n);
    check("enum_block", d && node_matches(d, S_IFBLK), d ? nz(udev_device_get_devnode(d)) : "no hda");
    d = find(u, "misc", "uinput", &n);
    check("enum_misc", d && node_matches(d, S_IFCHR), d ? nz(udev_device_get_devnode(d)) : "no uinput");
    d = find(u, "dmi", "id", &n);
    check("enum_dmi", d && udev_device_get_sysattr_value(d, "sys_vendor"), d ? nz(udev_device_get_sysattr_value(d, "sys_vendor")) : "no dmi");
}

static int readable(const char *path) {
    char byte;
    int fd = open(path, O_RDONLY);
    int ok = fd >= 0 && read(fd, &byte, 1) == 1;
    if (fd >= 0) close(fd);
    return ok;
}

// Links in the middle of a path, `.` and `..` in /sys, /proc and /dev, and O_NOFOLLOW on a link.
static void paths(void) {
    struct stat st;
    check("path_through_link", readable("/sys/class/net/lo/address") && readable("/sys/class/input/event0/device/name"),
          "/sys/class/net/lo/address");
    check("path_stat_follows", stat("/sys/class/net/lo", &st) == 0 && S_ISDIR(st.st_mode) &&
          lstat("/sys/class/net/lo", &st) == 0 && S_ISLNK(st.st_mode), "/sys/class/net/lo");
    int dir = open("/sys/class/input", O_PATH | O_DIRECTORY);
    int up = openat(dir, "..", O_PATH | O_NOFOLLOW);
    int self = openat(dir, ".", O_PATH);
    check("path_dots", up >= 0 && self >= 0 && readable("/proc/self/../version") && readable("/sys/class/net/lo/../lo/mtu"),
          "openat ..");
    int link = openat(dir, "event0", O_PATH | O_NOFOLLOW);
    check("path_nofollow", link >= 0 && fstat(link, &st) == 0 && S_ISLNK(st.st_mode), "event0");
    check("uevent_seqnum", readable("/sys/kernel/uevent_seqnum"), "/sys/kernel/uevent_seqnum");
    close(link);
    close(self);
    close(up);
    close(dir);
}

static int make_pad(void) {
    int fd = open("/dev/uinput", O_RDWR | O_NONBLOCK);
    if (fd < 0) return -1;
    ioctl(fd, UI_SET_EVBIT, EV_KEY);
    ioctl(fd, UI_SET_EVBIT, EV_ABS);
    ioctl(fd, UI_SET_KEYBIT, BTN_SOUTH);
    ioctl(fd, UI_SET_KEYBIT, BTN_EAST);
    ioctl(fd, UI_SET_KEYBIT, BTN_START);
    for (int axis = ABS_X; axis <= ABS_Y; axis++) {
        struct uinput_abs_setup a = { .code = (uint16_t)axis, .absinfo = { .minimum = -32768, .maximum = 32767 } };
        if (ioctl(fd, UI_ABS_SETUP, &a) < 0) return -1;
    }
    struct uinput_setup s = { .id = { .bustype = BUS_USB, .vendor = 0x1234, .product = 0x5678, .version = 1 } };
    strcpy(s.name, PAD_NAME);
    if (ioctl(fd, UI_DEV_SETUP, &s) < 0 || ioctl(fd, UI_DEV_CREATE) < 0) return -1;
    return fd;
}

static void emit(int fd, int type, int code, int value) {
    struct input_event ev = { .type = (uint16_t)type, .code = (uint16_t)code, .value = value };
    if (write(fd, &ev, sizeof ev) != (ssize_t)sizeof ev) printf("T devices.emit FAIL errno=%d\n", errno);
}

// Waits for a monitor event of `action` whose sysname starts with `prefix`.
static struct udev_device *await(struct udev_monitor *m, const char *action, const char *prefix, int ms) {
    struct pollfd p = { .fd = udev_monitor_get_fd(m), .events = POLLIN };
    while (poll(&p, 1, ms) > 0) {
        struct udev_device *d = udev_monitor_receive_device(m);
        if (!d) continue;
        printf("monitor: %s %s %s\n", nz(udev_device_get_action(d)), nz(udev_device_get_subsystem(d)), nz(udev_device_get_sysname(d)));
        if (strcmp(nz(udev_device_get_action(d)), action) == 0 && strncmp(udev_device_get_sysname(d), prefix, strlen(prefix)) == 0)
            return d;
        udev_device_unref(d);
    }
    return NULL;
}

static struct udev_monitor *watch(struct udev *u, const char *subsys) {
    struct udev_monitor *m = udev_monitor_new_from_netlink(u, "udev");
    if (!m) return NULL;
    udev_monitor_filter_add_match_subsystem_devtype(m, subsys, NULL);
    return udev_monitor_enable_receiving(m) < 0 ? NULL : m;
}

// Opens `path` in a child that dropped to uid 1000 or took an app label; returns 0 or the errno.
static int open_as(const char *path, int app_label) {
    pid_t p = fork();
    if (p == 0) {
        if (app_label) { if (syscall(SYS_OSUM_ORIGIN, ORIGIN_SET, APP_LABEL, sizeof APP_LABEL - 1) != 0) _exit(200); }
        else if (setgid(1000) != 0 || setuid(1000) != 0) _exit(201);
        int fd = open(path, O_RDONLY | O_NONBLOCK);
        _exit(fd < 0 ? errno : 0);
    }
    int status = 0;
    waitpid(p, &status, 0);
    return WIFEXITED(status) ? WEXITSTATUS(status) : 255;
}

static void rights(const char *pad) {
    char detail[64];
    int kbd = open_as("/dev/input/event0", 0), own = open_as(pad, 0), ui = open_as("/dev/uinput", 0);
    snprintf(detail, sizeof detail, "kbd=%d pad=%d uinput=%d", kbd, own, ui);
    check("rights_user", kbd == EACCES && own == 0 && ui == EACCES, detail);
    kbd = open_as("/dev/input/event0", 1);
    own = open_as(pad, 1);
    ui = open_as("/dev/uinput", 1);
    snprintf(detail, sizeof detail, "kbd=%d pad=%d uinput=%d", kbd, own, ui);
    check("rights_app_label", kbd == EACCES && own == 0 && ui == EACCES, detail);
}

static void evdev_queries(const char *pad) {
    int fd = open(pad, O_RDONLY | O_NONBLOCK);
    char name[80] = "";
    unsigned long keys[KEY_CNT / (8 * sizeof(long)) + 1] = { 0 };
    struct input_absinfo abs = { 0 };
    int ok = fd >= 0 && ioctl(fd, EVIOCGNAME(sizeof name), name) > 0 && strcmp(name, PAD_NAME) == 0;
    ok = ok && ioctl(fd, EVIOCGBIT(EV_KEY, sizeof keys), keys) > 0 && (keys[BTN_SOUTH / 64] >> (BTN_SOUTH % 64) & 1);
    ok = ok && ioctl(fd, EVIOCGABS(ABS_X), &abs) == 0 && abs.maximum == 32767;
    check("evdev_ioctls", ok, name);
    if (fd >= 0) close(fd);
}

static void sdl_pad(int ui) {
    char detail[96];
    SDL_SetHint("SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS", "1");
    if (SDL_Init(SDL_INIT_JOYSTICK) != 0) { check("sdl_init", 0, SDL_GetError()); return; }
    int n = SDL_NumJoysticks();
    SDL_Joystick *j = n > 0 ? SDL_JoystickOpen(0) : NULL;
    snprintf(detail, sizeof detail, "n=%d name=%s", n, j ? nz(SDL_JoystickName(j)) : "-");
    check("sdl_detects_pad", j && SDL_JoystickNumButtons(j) >= 3 && SDL_JoystickNumAxes(j) >= 2, detail);
    if (!j) return;
    emit(ui, EV_KEY, BTN_SOUTH, 1);
    emit(ui, EV_ABS, ABS_X, 20000);
    emit(ui, EV_SYN, SYN_REPORT, 0);
    int button = 0, axis = 0;
    for (int i = 0; i < 100 && !(button && axis > 10000); i++) {
        usleep(20000);
        SDL_PumpEvents();
        button = SDL_JoystickGetButton(j, 0);
        axis = SDL_JoystickGetAxis(j, 0);
    }
    snprintf(detail, sizeof detail, "button0=%d axis0=%d", button, axis);
    check("sdl_gets_input", button == 1 && axis > 19000 && axis < 21000, detail);
}

static void gamepad(struct udev *u) {
    struct udev_monitor *m = watch(u, "input");
    check("monitor_open", m != NULL, m ? "udev" : "failed");
    if (!m) return;
    int ui = make_pad();
    check("uinput_create", ui >= 0, ui >= 0 ? "ok" : strerror(errno));
    if (ui < 0) return;
    struct udev_device *d = await(m, "add", "event", 3000);
    const char *node = d ? udev_device_get_devnode(d) : NULL;
    check("monitor_add", d && node && udev_device_get_property_value(d, "ID_INPUT_JOYSTICK"), nz(node));
    if (!node) return;
    char pad[64];
    snprintf(pad, sizeof pad, "%s", node);
    evdev_queries(pad);
    rights(pad);
    sdl_pad(ui);
    ioctl(ui, UI_DEV_DESTROY);
    close(ui);
    struct udev_device *gone = await(m, "remove", "event", 3000);
    check("monitor_remove", gone != NULL, gone ? udev_device_get_sysname(gone) : "no remove event");
    struct stat st;
    check("node_gone", stat(pad, &st) != 0 && errno == ENOENT, pad);
    SDL_Quit();
}

// The raw HID side of the QEMU USB tablet; the gate presses its button while this waits for a report.
static void hidraw_tablet(struct udev *u) {
    struct udev_device *d = find(u, "hidraw", "hidraw", NULL);
    struct udev_device *hid = d ? udev_device_get_parent_with_subsystem_devtype(d, "hid", NULL) : NULL;
    const char *id = hid ? udev_device_get_property_value(hid, "HID_ID") : NULL;
    check("hidraw_enum", d && node_matches(d, S_IFCHR) && id, nz(id));
    const char *node = d ? udev_device_get_devnode(d) : NULL;
    int fd = node ? open(node, O_RDWR | O_NONBLOCK) : -1;
    if (fd < 0) { check("hidraw_ioctls", 0, "no node"); return; }
    struct hidraw_devinfo info = { 0 };
    struct hidraw_report_descriptor desc = { 0 };
    int size = 0;
    int ok = ioctl(fd, HIDIOCGRDESCSIZE, &size) == 0 && size > 0 && size <= HID_MAX_DESCRIPTOR_SIZE;
    desc.size = ok ? (uint32_t)size : 0;
    ok = ok && ioctl(fd, HIDIOCGRDESC, &desc) == 0 && desc.value[0] == 0x05;
    ok = ok && ioctl(fd, HIDIOCGRAWINFO, &info) == 0 && info.vendor == QEMU_TABLET_VENDOR;
    char detail[64];
    snprintf(detail, sizeof detail, "desc=%d vendor=%04x", size, (unsigned)(uint16_t)info.vendor);
    check("hidraw_ioctls", ok, detail);
    int user = open_as(node, 0);
    snprintf(detail, sizeof detail, "errno=%d", user);
    check("hidraw_rights", user == EACCES, detail);
    printf("T devices.hidraw_waiting PASS -\n");
    fflush(stdout);
    struct pollfd p = { .fd = fd, .events = POLLIN };
    unsigned char report[64];
    ssize_t n = poll(&p, 1, 30000) > 0 ? read(fd, report, sizeof report) : -1;
    snprintf(detail, sizeof detail, "bytes=%zd", n);
    check("hidraw_report", n > 0, detail);
    close(fd);
}

// The gate plugs a USB keyboard and pulls it again while this waits.
static void usb_hotplug(struct udev *u) {
    struct udev_monitor *m = watch(u, "usb");
    if (!m) { check("usb_add", 0, "no monitor"); return; }
    printf("T devices.usb_waiting PASS -\n");
    fflush(stdout);
    struct udev_device *d = await(m, "add", "1-", 60000);
    check("usb_add", d != NULL, d ? udev_device_get_sysname(d) : "no event");
    if (!d) return;
    struct udev_device *listed = find(u, "usb", "1-", NULL);
    check("usb_listed", listed != NULL, listed ? udev_device_get_sysname(listed) : "not in /sys");
    struct udev_device *gone = await(m, "remove", "1-", 60000);
    check("usb_remove", gone != NULL, gone ? udev_device_get_sysname(gone) : "no event");
}

int main(void) {
    struct udev *u = udev_new();
    if (!u) { check("udev_new", 0, "NULL"); return 1; }
    paths();
    enumeration(u);
    gamepad(u);
    hidraw_tablet(u);
    usb_hotplug(u);
    printf("T devices.end PASS -\n");
    return 0;
}
