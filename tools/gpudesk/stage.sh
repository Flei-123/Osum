#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Puts the compositor's sources on top of the user program tree: it shares the chrome painters (wmd.*) and what they
# import, and Firn resolves those relative to the folder of the program.
# usage: tools/gpudesk/stage.sh <gpudesk source folder> <empty target folder>
set -eu
[ $# -eq 2 ] || { echo "usage: $0 <source folder> <target folder>" >&2; exit 2; }
users=$(cd "$(dirname "$0")/../../kernel/user" && pwd)
cp -rs "$users/." "$2/"
for f in "$1"/*.fi "$1"/compose.spv; do
    name=$(basename "$f")
    # a name clash would silently replace a user module (and a plain cp would write through the link)
    [ ! -e "$2/$name" ] || { echo "$name exists in kernel/user too" >&2; exit 1; }
    cp "$f" "$2/$name"
done
