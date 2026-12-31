# SPDX-License-Identifier: GPL-2.0-only
"""Per package: what Debian's maintainer scripts and alternatives would set up on a real system."""
import hostpie
import devtree


def dev_base(stage, _cache, _versions):
    devtree.link(stage, "usr/bin/awk", "mawk")
    devtree.ca_certificates(stage)


def dev_c(stage, cache, versions):
    hostpie.install(stage, cache, versions["cpp-14-x86-64-linux-gnu"])
    devtree.link(stage, "usr/bin/cc", "gcc")
    devtree.link(stage, "usr/bin/c++", "g++")


def dev_node(stage, _cache, _versions):
    # `npm install -g` must land in the user's own tree (~/.local/bin is in PATH), never in /usr.
    devtree.write_file(stage, "etc/npmrc", "prefix=${HOME}/.local\n")


STEPS = {"dev-base": dev_base, "dev-c": dev_c, "dev-node": dev_node}


def run(name, stage, cache, versions):
    if name in STEPS:
        STEPS[name](stage, cache, versions)
