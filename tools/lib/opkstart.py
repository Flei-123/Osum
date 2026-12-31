# SPDX-License-Identifier: GPL-2.0-only
"""The `start` file of store packages whose app is started by a launcher of the system."""

# The machine code lies in the payload parts, where the package builder cannot measure it; a package without an
# architecture never reaches the catalog of a device.
PAYLOAD_ARCH = "arch=x86_64"


def system_start(program):
    """A copy of the launcher inside the package would never see a fix that a system update brings."""
    return "#!/bin/%s\n" % program
