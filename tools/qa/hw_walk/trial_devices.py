# SPDX-License-Identifier: GPL-2.0-only
"""The devices the GPU trial can run on: bridge id, boot disk and stage table in one registry, no per-device branches elsewhere."""
from dataclasses import dataclass

import gpu_stages


@dataclass(frozen=True)
class TrialDevice:
    key: str
    label: str            # prefix of the metric names
    bridge_id: str
    esp_partition: str    # block device that holds osboot.cfg
    wlock_disk: str       # `echo unlock <disk> > /dev/wlock` opens the disk for writes; the ESP is read-only before that
    lock_file: str        # one worker at a time may reboot the device
    stage_table: dict
    stage_order: tuple


SURFACE = TrialDevice("surface", "Surface", "osum-d419eb43da00", "/dev/nvme0p2", "nvme0",
                      "/root/jarvis/data/surface-device.owner", gpu_stages.STAGES, gpu_stages.DEFAULT_ORDER)
HP = TrialDevice("hp", "HP", "osum-13c1e04076bf", "/dev/sda1", "sda",
                 "/root/jarvis/data/hp-device.owner", gpu_stages.GEN9_STAGES, gpu_stages.GEN9_ORDER)

DEVICES = {device.key: device for device in (SURFACE, HP)}
