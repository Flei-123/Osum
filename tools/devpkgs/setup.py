# SPDX-License-Identifier: GPL-2.0-only
"""Per package: what Debian's maintainer scripts and alternatives would set up on a real system."""
import tree


def dev_base(stage):
    tree.link(stage, "usr/bin/awk", "mawk")
    tree.ca_certificates(stage)


def dev_c(stage):
    tree.link(stage, "usr/bin/cc", "gcc")
    tree.link(stage, "usr/bin/c++", "g++")


def dev_node(stage):
    # `npm install -g` must land in the user's own tree (~/.local/bin is in PATH), never in /usr.
    tree.write_file(stage, "etc/npmrc", "prefix=${HOME}/.local\n")


STEPS = {"dev-base": dev_base, "dev-c": dev_c, "dev-node": dev_node}


def run(name, stage):
    if name in STEPS:
        STEPS[name](stage)
