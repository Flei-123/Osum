#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Sourced by gates that build an older revision: `old_tree <ref> <dir> [paths...]` unpacks it into <dir>.

# Build scripts find their repo root with `git rev-parse`, so an unpacked archive needs a repo of its own.
old_tree() {
    local ref=$1 dir=$2
    shift 2
    mkdir -p "$dir" && git archive "$ref" "$@" | tar -x -C "$dir" && git init -q "$dir"
}
