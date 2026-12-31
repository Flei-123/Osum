# SPDX-License-Identifier: GPL-2.0-only
"""The `start` file of store packages whose app is started by a launcher of the system."""


def system_start(program):
    """A copy of the launcher inside the package would never see a fix that a system update brings."""
    return "#!/bin/%s\n" % program
