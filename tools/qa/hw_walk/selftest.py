import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from bridge import Reply
from context import Context
from hwinv import driver_offers
from checks import gpu_engines
from registry import load_all

CANNED = {
    "/bin/cat /proc/battery": "ende 0\npresent=1 valid=1 percent=95 state=0 full=4229 rem=4055 bif=1 bst=1\n",
    "/bin/cat /proc/thermal": "ende 0\nzone \\_TZ.CPUZ temp_c=46.0 present=1\n",
    "/bin/cat /proc/cmdline": "ende 0\nosum vfs intelgpu intelgpuedid intelgpuflip intelgpublit\n",
    "/bin/cat /proc/intelgpu": "ende 0\ndevice=0x5916\ngen=95\nedp_enabled=1\nplane_enabled=1\npanel_on=1\nrefresh_mhz=60049\nedid_status=ok\nmfg=AUO\nmode=1920x1080\nflip_status=5\nflip_count=0\nflip_rollback=0\nblit_status=1\nblit_hangs=0\nwrites=31\ndenied=0\n",
    "/bin/cat /proc/s3": "ende 0\nversion 1\nwhy 2\nwhy_text no FACS\nfacs 0x00000000\nslp_typ_a 0\ncycles 0\n",
    "/bin/cat /proc/inputdevs": "ende 0\ni2c_ctrls=3 i2c_devs=0 i2c_hung=1 i2c_aml=0 hid_devs=0\n",
    "/bin/cat /proc/hotkeys": "ende 0\nevents 3\nunknown 2\nactions 1\n",
    "/bin/cat /etc/jarvis/permissions.conf": "ende 0\ncommand_allowed = /bin/ls\ninput = no\n",
    "/bin/grep uvc /proc/usb": "ende 0\nuvc: 05c8:080b slot=2 step=streamed why=0 frame=0 640x480 bytes=1340956 err=0\nuvc: 05c8:0396 slot=3 step=busy why=0 bytes=0\n",
    "/bin/cat /proc/features": ("ende 0\nstore valid\njournal ok\narming ready\n"
                                "feature psr maturity=auto status=armed strikes=0 confirmed=0 banned=0 reason=none\n"
                                "feature dc maturity=auto status=pending strikes=0 confirmed=0 banned=0 reason=none\n"
                                "feature vbl maturity=auto status=banned strikes=2 confirmed=0 banned=1 reason=watchdog\n"),
}
# Two reads of the same command (idle window): each entry is the list of answers in order.
GPU_COUNTERS = "/bin/grep gpu0. /proc/gpu"
IDLE_GPU = ["ende 0\ngpu0.eng_n 100\ngpu0.eng_render 1\ngpu0.eng_copy 0\ngpu0.eng_video 0\ngpu0.eng_enhance 0\ngpu0.comp_eng_ops 10\ngpu0.comp_eng_fallback 0\n",
            "ende 0\ngpu0.eng_n 116\ngpu0.eng_render 1\ngpu0.eng_copy 0\ngpu0.eng_video 0\ngpu0.eng_enhance 0\ngpu0.comp_eng_ops 30\ngpu0.comp_eng_fallback 0\n"]
STUCK_BUSY_GPU = [IDLE_GPU[0], "ende 0\ngpu0.eng_n 116\ngpu0.eng_render 17\ngpu0.eng_copy 16\ngpu0.eng_video 16\ngpu0.eng_enhance 16\ngpu0.comp_eng_ops 30\ngpu0.comp_eng_fallback 4\n"]


class FakeBridge:
    device = "fake"

    def __init__(self, leak, answers=None):
        self.leak = leak
        self.answers = {k: list(v) for k, v in (answers or {}).items()}

    def request(self, method, path, body=None, key="", timeout=40):
        return (403 if key is None or key == "x" * 32 else 200), {}, b""

    def run(self, command, timeout=90):
        if command in self.answers:
            queue = self.answers[command]
            return Reply(200, "ok", queue.pop(0) if len(queue) > 1 else queue[0])
        if command in CANNED:
            return Reply(200, "ok", CANNED[command])
        if command.startswith("/bin/cat /etc/") and self.leak:
            return Reply(200, "ok", "ende 0\nsecret-content\n")
        return Reply(200, "failed", "program not allowed by `command_allowed`")

    def read(self, path, timeout=90):
        return Reply(200, "failed", "path not allowed by `read`")

    def job(self, kind, target="", value="", timeout=90):
        return Reply(200, "failed", "not allowed")


def run_group(name, leak=False, answers=None):
    ctx = Context(FakeBridge(leak, answers), active=True)
    group = [g for g in load_all() if g["name"] == name][0]
    return group["fn"](ctx)


def main():
    passed = failed = 0

    def expect(label, cond):
        nonlocal passed, failed
        print(("OK    " if cond else "FAIL  ") + label)
        passed, failed = passed + cond, failed + (not cond)

    clean = run_group("access")
    expect("clean device: no FAIL in access", not any(r.status == "FAIL" for r in clean))
    expect("counter-proof: leaking cat is caught", sum(r.status == "FAIL" for r in run_group("access", leak=True)) == 3)
    bat = run_group("battery")
    expect("battery percent consistent", any(r.name == "percent consistent" and r.status == "OK" for r in bat))
    gpu = run_group("gpu")
    expect("gpu: EDID and pipe pass, failed flip and blit are caught", [r.status for r in gpu if r.name in ("EDID read over DP-AUX", "eDP pipe running")] == ["OK", "OK"]
           and [r.status for r in gpu if r.name in ("double buffer flip self-test", "blitter submissions")] == ["FAIL", "FAIL"])
    gen12 = {"/bin/cat /proc/intelgpu": [CANNED["/bin/cat /proc/intelgpu"].replace("device=0x5916", "device=0x9a49").replace("gen=95", "gen=120")]}
    unknown = {"/bin/cat /proc/intelgpu": [CANNED["/bin/cat /proc/intelgpu"].replace("gen=95", "gen=0")]}
    expect("gpu: a Gen12 device id passes, an unrecognised generation is caught",
           [r.status for r in run_group("gpu", answers=gen12) if r.name == "device id"] == ["OK"]
           and [r.status for r in run_group("gpu", answers=unknown) if r.name == "device id"] == ["FAIL"])
    expect("standby: missing FACS is caught", any(r.name == "FACS found" and r.status == "FAIL" for r in run_group("standby")))
    expect("input: no I2C-HID device is caught", any(r.name.startswith("I2C-HID") and r.status == "FAIL" for r in run_group("input")))
    gpu_engines.IDLE_WINDOW_SECONDS = 0
    idle = run_group("gpu_engines", answers={GPU_COUNTERS: IDLE_GPU})
    expect("gpu_engines: idle engines and no fallback pass", [r.status for r in idle] == ["OK", "OK", "OK"])
    stuck = run_group("gpu_engines", answers={GPU_COUNTERS: STUCK_BUSY_GPU})
    expect("gpu_engines: engines stuck at 100 % and a compositor fallback are caught", [r.status for r in stuck] == ["OK", "FAIL", "FAIL"])
    ladder = run_group("features")
    expect("features: clean ban is a WARN, the ladder itself passes", not any(r.status == "FAIL" for r in ladder) and any(r.name == "banned: vbl" and r.status == "WARN" for r in ladder))
    lost = {"/bin/cat /proc/features": [CANNED["/bin/cat /proc/features"].replace("store valid", "store lost")]}
    expect("features: a lost CMOS store is caught", any(r.name == "state store" and r.status == "FAIL" for r in run_group("features", answers=lost)))
    expect("features: missing /proc/features is caught", any(r.status == "FAIL" for r in run_group("features", answers={"/bin/cat /proc/features": ["ende 1\n"]})))
    cams = run_group("camera")
    expect("camera: streamed camera passes, the idle IR camera only warns", any(r.name == "at least one camera streamed" and r.status == "OK" for r in cams) and any(r.status == "WARN" for r in cams))
    feed = ("dev pci 8086:9d3d drv=xhci state=installed pkg=x\n"
            "dev pci 8086:9d61 drv=none state=available pkg=drv-intelthc ver=2 tier=stable size=9\n"
            "dev usb 05c8:080b drv=none state=missing\ndrvfeed: ok\n")
    offers, gaps = driver_offers(feed)
    expect("driver offers: a driverless device with a catalog match is offered, one without is a gap, bound ones are ignored",
           [o["pkg"] for o in offers] == ["drv-intelthc"] and [g["id"] for g in gaps] == ["05c8:080b"])
    expect("driver offers: an empty feed yields nothing", driver_offers("") == ([], []))
    print("selftest: %d OK / %d FAIL" % (passed, failed))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
