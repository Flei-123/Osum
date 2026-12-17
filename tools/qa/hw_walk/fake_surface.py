# SPDX-License-Identifier: GPL-2.0-only
"""In-memory Surface for the offline selftest of the whole GPU trial (`gpu_trial.py run`).

Adds to FakeBridge: a boot state machine (a reboot loads the trial words from the ESP cmdline), the /proc files the
trial reads, `ota`, and the 2 KB reply limit of the real bridge. Unknown commands are still refused, so a new command in
the trial fails the selftest until this fake learns it.
"""
from fake_bridge import ESP, FakeBridge
from gpu_stages import SURFACE_CYCLES_PER_MS

CFG = ESP + "/osboot.cfg"
REPLY_LIMIT = 2048
# Like the real `ota system status`: the staged line comes after a fetch log that is longer than the trial log line.
OTA_STATUS_CLEAN = "system: installed build 8803\nsystem: no update pending\n"
PROMOTE_POLLS = 2
OTA_STATUS_RUNNING = "system: apply running pid=527\nsystem: apply log:\n" + "fetch: octets 94540\n" * 4
OTA_STATUS_STAGED = ("system: installed build 8759\nsystem: pending trial of build\nsystem: apply done\nsystem: apply log:\n"
                     + "fetch: octets 94540\n" * 20 + "system: staged in slot B, restart to install\n")
BASE_FIELDS = {"blit_status": 7, "blit_verified": 1, "blit_submits": 4, "blit_errors": 0, "blit_hangs": 0, "blit_resets": 0, "blit_strikes": 0,
               "hang_test": 0, "ppgtt_status": 4, "ppgtt_bad": 0, "flip_status": 7, "back_alias": 4, "back_sync_cyc_avg": 1292451}
WORD_FIELDS = {
    "intelgpublit": {"hang_test": 1, "blit_hangs": 1, "blit_resets": 1, "blit_errors": 1, "hang_cycles": 12 * SURFACE_CYCLES_PER_MS},
    "intelgpucoh": {"coh_status": 1, "coh_write": 1, "coh_read": 1, "coh_mode": 2},
    "intelgpucomp": {"comp_status": 7, "comp_variant": 1, "comp_ops": 40},
    "intelgpucompwb": {"comp_status": 7, "comp_variant": 2, "comp_ops": 40, "coh_status": 1, "coh_write": 1, "coh_read": 1},
    "intelgpurcs": {"rcs_status": 7, "rcs_engine": 1, "rcs_submits": 6, "rcs_seqno": 6, "rcs_magic": 1, "rcs_pipe_magic": 1, "rcs_mocs": 96,
                    "rcs_3d_status": 7, "rcs_px_bg": "0xff000040", "rcs_px_solid": "0xffff0000", "rcs_px_blend": "0xff804040",
                    "rcs_px_blend_bg": "0xff004060", "rcs_acthd": "0x00000000", "rcs_ipehr": "0x00000000", "rcs_eir": "0x00000000",
                    "rcs_hangs": 1, "rcs_resets": 1, "rcs_strikes": 0, "rcs_errors": 0, "rcs_hang_test": 1, "rcs_hang_cycles": 11 * SURFACE_CYCLES_PER_MS},
    "intelgpuddb": {"cursor_status": 5, "cursor_alloc": 5, "cursor_errors": 0, "hw_cursor": 1},
}
# Gen9 runs no deliberate hang test: the word only turns the engine on.
GEN9_WORD_FIELDS = dict(WORD_FIELDS, intelgpublit={})
# The real kernel prints blit_/hang_/ppgtt_ fields only while the engine is wanted (a word, or the default of its generation).
ENGINE_WORDS = ("intelgpublit", "intelgpucoh", "intelgpucomp", "intelgpucompwb", "intelgpurcs")
ENGINE_FIELD_PREFIXES = ("blit_", "hang_", "ppgtt_")
# Microseconds the compositor needs per frame in each configuration: the numbers the metrics must reproduce.
US_PER_FRAME = {"intelgpucomp": 900, "intelgpucompwb": 400}
CPU_US_PER_FRAME = 1500
FRAMES_PER_READ = 10
DOWN_POLLS = 2


class FakeSurface(FakeBridge):
    def __init__(self, cmdline="osum safeauto", build=8759, gen9=False):
        cfg = "default 1\n\nentry 1\ncmdline %s\n" % cmdline
        super().__init__({CFG: cfg})
        self.gen9 = gen9
        self.word_fields = GEN9_WORD_FIELDS if gen9 else WORD_FIELDS
        self.build = build
        self.booted = []
        self.down_left = 0
        self.override = None  # (word, fields): fields replace the normal ones while that word is booted
        self.boots = 0
        self.never_up_after = None
        self.ota_polls = 0
        self.update_pending = False  # staged by `apply`, cleared once the kernel is promoted after a reboot
        self.promote_left = None
        self.reboots_unpromoted = 0
        self.commands = []
        self.frames = 0
        self.frame_us = 0
        self.max_reply = 0

    def words_now(self):
        for line in self.files[CFG].split("\n"):
            if line.startswith("cmdline "):
                return [w for w in line.split()[1:] if w.startswith("intelgpu")]
        return []

    def reboot(self):
        self.boots += 1
        if self.update_pending:
            self.reboots_unpromoted += 1
            self.promote_left = PROMOTE_POLLS
        self.booted = self.words_now()
        self.down_left = DOWN_POLLS
        self.frames = self.frame_us = 0
        if self.never_up_after is not None and self.boots > self.never_up_after:
            self.down_left = 10 ** 9

    def online(self):
        if self.down_left > 0:
            self.down_left -= 1
            return False
        return True

    def fields(self):
        out = dict(BASE_FIELDS)
        for word in self.booted:
            out.update(self.word_fields.get(word, {}))
        if self.override and self.override[0] in self.booted:
            out.update(self.override[1])
        if self.gen9 and not any(word in ENGINE_WORDS for word in self.booted):
            out = {key: value for key, value in out.items() if not key.startswith(ENGINE_FIELD_PREFIXES)}
        return out

    def us_per_frame(self):
        return next((US_PER_FRAME[w] for w in self.booted if w in US_PER_FRAME), CPU_US_PER_FRAME)

    def reply(self, body="", code=0):
        self.max_reply = max(self.max_reply, len(body))
        assert len(body) < REPLY_LIMIT, "reply of %d bytes would stall the real bridge" % len(body)
        return super().reply(body, code)

    def proc_gpu(self):
        self.frames += FRAMES_PER_READ
        self.frame_us += FRAMES_PER_READ * self.us_per_frame()
        return "gpu0.comp_n %d\ngpu0.comp_us %d\ngpu0.comp_us_max 9000\ngpu0.comp_slow 0\n" % (self.frames, self.frame_us)

    def sh(self, inner):
        if inner == "/bin/cat /proc/gpu > /tmp/gpu.txt":
            self.files["/tmp/gpu.txt"] = self.proc_gpu()
            return self.reply()
        if inner == "/bin/cat /proc/sysmon > /tmp/sm.txt":
            self.files["/tmp/sm.txt"] = "# tick cpu_pct frames_free rd_blocks wr_blocks rx_octets tx_octets\n" + "".join("%d 2 1000 0 0 0 0\n" % i for i in range(60))
            return self.reply()
        if inner == "/bin/reboot &":
            self.reboot()
            return self.reply()
        return super().sh(inner)

    def grep(self, pattern, path):
        if path == "/proc/intelgpu":
            return self.reply("".join("%s=%s\n" % (k, v) for k, v in sorted(self.fields().items()) if pattern in "%s=%s" % (k, v)))
        return self.reply("".join(l + "\n" for l in self.files[path].split("\n") if pattern in l))

    def ota(self, words):
        if words[1:3] == ["system", "apply"]:
            self.build = 8803
            self.update_pending = True
            return self.reply("started\n")
        if words[1:3] == ["system", "status"]:
            return self.reply(self.ota_status())
        if words[1:2] == ["confirm"]:
            return self.reply("confirmed\n")
        raise AssertionError("fake surface: unknown ota command %s" % words)

    def ota_status(self):
        self.ota_polls += 1
        if self.promote_left is None:
            return OTA_STATUS_STAGED if self.ota_polls > 1 else OTA_STATUS_RUNNING
        if self.promote_left > 0:
            self.promote_left -= 1
            return OTA_STATUS_STAGED
        self.update_pending = False
        return OTA_STATUS_CLEAN

    def run(self, command):
        self.commands.append(command)
        words = command.split()
        if command == "/bin/cat /proc/version":
            return self.reply("Osum build %d\n" % self.build)
        if command == "/bin/cat /proc/thermal":
            return self.reply("zone 0 present=1 temp_c=41.5\nzone 1 present=1 temp_c=38.0\n")
        if words[:2] == ["/bin/tail", "-n"] and len(words) == 4:
            return self.reply("".join(self.files[words[3]].split("\n", 1)[1].splitlines(True)[-int(words[2]):]))
        if words[:1] == ["/bin/grep"] and len(words) == 3 and (words[2] == "/proc/intelgpu" or not words[2].startswith(ESP)):
            return self.grep(words[1], words[2])
        if words[:1] == ["/bin/ota"]:
            return self.ota(words)
        return super().run(command)
