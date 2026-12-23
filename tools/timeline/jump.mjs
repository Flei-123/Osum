// SPDX-License-Identifier: GPL-2.0-only
// tools/timeline/jump.mjs -- going to a point in time, restartable after a power cut (docs/TIMELINE.md section 6).
//
// Order: capture "Now" (committed) -> JUMP_BEGIN {from, to} (committed) -> replace files one by one -> new version + JUMP_END (committed).
// An unfinished jump is rolled FORWARD on the next start: every step only depends on the target version, so repeating is safe.
import fs from 'node:fs';
import path from 'node:path';
import { JUMP_BEGIN, JUMP_END, VERSION } from './segment_log.mjs';

const TEMP = '.timeline-tmp';

function sameEntry(a, b) {
    return a !== undefined && a.size === b.size && a.mode === b.mode && a.chunks.join() === b.chunks.join();
}

function replaceFile(store, entry, step) {
    const file = path.join(store.root, entry.path);
    fs.mkdirSync(path.dirname(file), { recursive: true });
    const fd = fs.openSync(file + TEMP, 'w', entry.mode);
    fs.writeSync(fd, store.content(entry));
    step();
    fs.fdatasyncSync(fd);
    fs.closeSync(fd);
    fs.renameSync(file + TEMP, file);
    step();
}

function applyTarget(store, from, to, step) {
    const before = store.manifest(from);
    const target = store.manifest(to);
    const changes = [];
    for (const entry of target.values()) {
        if (sameEntry(before.get(entry.path), entry)) continue;
        replaceFile(store, entry, step);
        changes.push(entry);
    }
    for (const rel of before.keys()) {
        if (target.has(rel)) continue;
        fs.rmSync(path.join(store.root, rel), { force: true });
        changes.push({ path: rel });
        step();
    }
    return changes;
}

// The restored state is a version of its own: the timeline only ever grows, so "Now" stays reachable. It shares the batch
// with JUMP_END because a cut between the two would leave a history that disagrees with the files.
function finish(store, jump, step) {
    const version = { t: jump.t, changes: applyTarget(store, jump.from, jump.to, step) };
    store.log.add(VERSION, Buffer.from(JSON.stringify(version)));
    store.mark(JUMP_END, jump);
    store.apply(version);
    step();
    return version.changes.length;
}

// `dirty` are the paths with a change event that no version holds yet. `step` is the fault injection hook of the tests.
export function jumpTo(store, to, dirty = [], t = 0, step = () => {}) {
    if (dirty.length) store.save(dirty, t);
    const jump = { from: store.versions.length, to, t };
    step();
    store.mark(JUMP_BEGIN, jump);
    step();
    return { now: jump.from, files: finish(store, jump, step) };
}

export function resumeJump(store) {
    const jump = store.unfinishedJump;
    if (!jump) return false;
    finish(store, jump, () => {});
    store.unfinishedJump = null;
    return true;
}
